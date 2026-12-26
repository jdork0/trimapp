import Foundation
import GRDB

/// What a step sync starts from. Its result only fits this state, so saving
/// compares it again.
struct StepSyncState: Hashable, Sendable {
    /// Days are recalculated for this long, for workouts and steps that reach
    /// Health late.
    static let recentDays = 7

    /// The day steps were turned on.
    var since: LocalDate
    /// Days before `since` that have a row and are recent enough to be
    /// recalculated, from before steps were turned off and on again.
    var earlierDays: Set<LocalDate>
    /// The latest day stored since `since`.
    var latestDay: LocalDate?
    /// The first day to ask Health for, and when it starts.
    var from: LocalDate
    var start: Date
    /// When each workout that Trim has was, from `start` on. Ones that don't
    /// count or were deleted in Trim are included: their steps are still theirs.
    var workouts: [DateInterval]

    /// Nil when steps or exercise tracking is off.
    static func fetch(_ db: Database, now: Date) throws -> StepSyncState? {
        let settings = try AppSettings.fetch(db)
        let today = LocalDate.today(now: now)
        // `since` is after today when the phone moved to an earlier time zone.
        guard settings.exerciseMode != .off, let since = settings.stepsSince, since <= today else { return nil }
        let recent = today.adding(days: -(recentDays - 1))

        let latest = try LocalDate.fetchOne(
            db, sql: "SELECT max(date) FROM day_steps WHERE date BETWEEN ? AND ?", arguments: [since, today])
        let earlier = try LocalDate.fetchSet(
            db, sql: "SELECT date FROM day_steps WHERE date >= ? AND date < ?", arguments: [recent, since])
        // With nothing stored yet, Health may only now have been allowed.
        let resume = latest.map { max(since, min($0, recent)) } ?? since
        let from = min(resume, earlier.min() ?? resume)

        let calendar = Calendar.gregorian(timeZone: .current)
        guard let noon = from.noon(in: calendar) else { return nil }
        let start = calendar.startOfDay(for: noon)
        let workouts = try Row.fetchAll(
            db, sql: """
                SELECT start_at, end_at FROM exercise_entry WHERE health_uuid IS NOT NULL AND end_at > :start
                UNION
                SELECT start_at, end_at FROM health_deleted WHERE end_at > :start
                ORDER BY start_at, end_at
                """,
            arguments: ["start": start.timeIntervalSince1970])
        return StepSyncState(
            since: since, earlierDays: earlier, latestDay: latest, from: from, start: start,
            workouts: workouts.compactMap {
                let begin: Double = $0["start_at"], end: Double = $0["end_at"]
                guard begin < end else { return nil }
                return DateInterval(
                    start: Date(timeIntervalSince1970: begin), end: Date(timeIntervalSince1970: end))
            })
    }

    /// Whether a sync may store this day.
    func includes(_ date: LocalDate) -> Bool {
        date >= since || earlierDays.contains(date)
    }
}

/// Copies each day's steps from Apple Health.
///
/// A day missing from Health's answer is never treated as having no steps:
/// without access, Health answers as if there were none.
actor StepSync {
    private let database: AppDatabase
    private let workouts: HealthSync
    private let source: any StepSource
    /// Numbers the syncs, as two can overlap while they wait for Health.
    private var lastStarted = 0
    private var lastSaved = 0

    init(database: AppDatabase, workouts: HealthSync, source: any StepSource) {
        self.database = database
        self.workouts = workouts
        self.source = source
    }

    /// True when steps are on but this phone has never asked for access, as
    /// after importing a backup on a new phone.
    func needsAccess() async throws -> Bool {
        guard source.isAvailable, try database.stepSyncState(now: .now) != nil else { return false }
        return try await source.needsAccessRequest()
    }

    /// Asks for access, starts with today and syncs. When asking fails, steps
    /// stay off.
    func turnOn(now: Date = .now) async throws {
        try await source.requestAccess()
        try database.setStepsSince(.today(now: now))
        // It is on now; a failed sync is tried again the next time Trim opens.
        try? await sync(now: now)
    }

    /// Asks for access on a new phone and syncs, keeping the start day.
    func requestAccess() async throws {
        try await source.requestAccess()
        try? await sync()
    }

    /// Syncs workouts and then steps, each if it is on. In this order, a
    /// workout that arrives now is already left out of the steps. Steps don't
    /// depend on the workout sync succeeding.
    func sync(now: Date = .now) async throws {
        try? await workouts.sync(now: now)
        guard source.isAvailable, let state = try database.stepSyncState(now: now),
              try await !source.needsAccessRequest()
        else { return }
        lastStarted += 1
        let number = lastStarted
        let all = try await source.steps(from: state.start, to: now, excluding: [])
        guard !all.isEmpty else { return }
        let everyday = state.workouts.isEmpty
            ? all : try await source.steps(from: state.start, to: now, excluding: state.workouts)
        // A sync that started later has newer steps.
        guard number > lastSaved else { return }
        if try database.saveSteps(all: all, everyday: everyday, expected: state, now: now) {
            lastSaved = number
        }
    }
}
