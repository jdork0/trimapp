import GRDB
import XCTest
@testable import Trim

/// Stands in for Apple Health. Like the real one, it answers "no workouts"
/// without access.
private actor FakeSource: WorkoutSource {
    struct Failure: Error {}

    nonisolated let isAvailable: Bool
    var needsRequest = false
    var requestFails = false
    var queryFails = false
    var added: [HealthWorkout] = []
    var deleted: [UUID] = []
    var byID: [HealthWorkout] = []
    /// The anchor each query was given.
    private(set) var anchors: [Data?] = []
    private(set) var requests = 0
    /// Runs while a query is under way.
    var duringQuery: (@Sendable () throws -> Void)?

    init(isAvailable: Bool = true) { self.isAvailable = isAvailable }

    func update(_ change: @Sendable (isolated FakeSource) -> Void) { change(self) }

    func needsAccessRequest() -> Bool { needsRequest }
    func requestAccess() throws {
        requests += 1
        if requestFails { throw Failure() }
        needsRequest = false
    }
    func changes(since: Date, anchor: Data?) throws -> WorkoutChanges {
        anchors.append(anchor)
        if queryFails { throw Failure() }
        try duringQuery?()
        return WorkoutChanges(
            added: added.filter { $0.start >= since }, deleted: deleted, anchor: Data("anchor\(anchors.count)".utf8))
    }
    func workouts(ids: Set<UUID>) -> [HealthWorkout] { byID.filter { ids.contains($0.id) } }
}

final class HealthSyncTests: XCTestCase {
    private var db: AppDatabase!
    private var source: FakeSource!
    private var sync: HealthSync!
    private let now = HealthFixtures.start.addingTimeInterval(3600)
    private let since = HealthFixtures.start.addingTimeInterval(-3600)

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
        use(FakeSource())
    }

    private func use(_ source: FakeSource, device: String? = "phone") {
        self.source = source
        sync = HealthSync(database: db, source: source, deviceID: { device })
    }

    private func entries() throws -> [ExerciseEntry] {
        try db.healthEntries()
    }

    private func anchor() throws -> String? {
        try db.healthAnchor()
    }

    private func queries() async -> Int { await source.anchors.count }

    func testAddsWorkoutsAndContinuesFromTheAnchor() async throws {
        try db.setHealthSync(since: since)
        await source.update { $0.added = [HealthFixtures.workout(kcal: 210.4)] }
        try await sync.sync(now: now)
        let entry = try XCTUnwrap(entries().first)
        XCTAssertEqual(entry.description, "HIIT")
        XCTAssertEqual(entry.kcal, 210)
        XCTAssertEqual(entry.sourceName, "Fitness")
        XCTAssertEqual(entry.date, LocalDate(year: 2026, month: 12, day: 8))
        XCTAssertEqual(entry.createdAt, HealthFixtures.start.timeIntervalSince1970)

        try await sync.sync(now: now)
        XCTAssertEqual(try entries().count, 1)
        let anchors = await source.anchors
        XCTAssertEqual(anchors, [nil, Data("anchor1".utf8)])
    }

    func testDoesNothingWhenOffOrUnavailableOrNotAsked() async throws {
        await source.update { $0.added = [HealthFixtures.workout()] }
        try await sync.sync(now: now)
        var count = await queries()
        XCTAssertEqual(count, 0, "off")

        try db.setHealthSync(since: since)
        try db.setExerciseMode(.off)
        try await sync.sync(now: now)
        count = await queries()
        XCTAssertEqual(count, 0, "exercise off")

        try db.setExerciseMode(.trackedOnly)
        await source.update { $0.needsRequest = true }
        try await sync.sync(now: now)
        count = await queries()
        XCTAssertEqual(count, 0, "access never requested")

        use(FakeSource(isAvailable: false))
        try await sync.sync(now: now)
        count = await queries()
        XCTAssertEqual(count, 0, "no Apple Health")
        XCTAssertEqual(try entries(), [])
    }

    /// Without access Health answers as if it had no workouts. Nothing is
    /// deleted, and the anchor stays, so nothing is skipped afterwards.
    func testAnEmptyResultDeletesNothingAndKeepsTheAnchor() async throws {
        try db.setHealthSync(since: since)
        try await sync.sync(now: now)
        XCTAssertNil(try anchor(), "nothing seen yet")

        await source.update { $0.added = [HealthFixtures.workout()] }
        try await sync.sync(now: now)
        let saved = try XCTUnwrap(anchor())

        await source.update { $0.added = [] }
        try await sync.sync(now: now)
        XCTAssertEqual(try entries().count, 1)
        XCTAssertEqual(try anchor(), saved)
    }

    func testAFailedQueryChangesNothing() async throws {
        try db.setHealthSync(since: since)
        await source.update { $0.added = [HealthFixtures.workout()] }
        try await sync.sync(now: now)
        let before = (try entries(), try anchor())
        await source.update { $0.queryFails = true }
        do {
            try await sync.sync(now: now)
            XCTFail("The query failed")
        } catch is FakeSource.Failure {}
        XCTAssertEqual(try entries(), before.0)
        XCTAssertEqual(try anchor(), before.1)
    }

    func testFillsInCaloriesThatArriveLate() async throws {
        try db.setHealthSync(since: since)
        let id = UUID()
        await source.update { $0.added = [HealthFixtures.workout(id: id, kcal: nil)] }
        try await sync.sync(now: now)
        XCTAssertEqual(try entries().map(\.kcal), [0])

        await source.update {
            $0.added = []
            $0.byID = [HealthFixtures.workout(id: id, kcal: 199.6)]
        }
        try await sync.sync(now: now.addingTimeInterval(8 * 86_400))
        XCTAssertEqual(try entries().map(\.kcal), [0], "after 7 days it stops looking")
        try await sync.sync(now: now)
        XCTAssertEqual(try entries().map(\.kcal), [200])
    }

    func testAnAnchorFromAnotherPhoneIsIgnored() async throws {
        try db.setHealthSync(since: since)
        let workout = HealthFixtures.workout()
        await source.update { $0.added = [workout] }
        try await sync.sync(now: now)

        use(FakeSource(), device: "new phone")
        var moved = workout
        moved.id = UUID()
        await source.update { [moved] in $0.added = [moved] }
        try await sync.sync(now: now)
        let anchors = await source.anchors
        XCTAssertEqual(anchors, [nil])
        XCTAssertEqual(try entries().map(\.healthUuid), [moved.id.uuidString], "the same workout with a new ID")
        XCTAssertEqual(try anchor()?.hasPrefix("new phone:"), true)
    }

    func testWithNoPhoneIDNoAnchorIsSaved() async throws {
        use(FakeSource(), device: nil)
        try db.setHealthSync(since: since)
        await source.update { $0.added = [HealthFixtures.workout()] }
        try await sync.sync(now: now)
        XCTAssertEqual(try entries().count, 1)
        XCTAssertNil(try anchor())
    }

    /// Turning it off while a query runs throws the query's result away.
    func testAResultThatArrivesAfterTurningOffIsDropped() async throws {
        try db.setHealthSync(since: since)
        await source.update { [db] in
            $0.added = [HealthFixtures.workout()]
            $0.duringQuery = { try db!.setHealthSync(since: nil) }
        }
        try await sync.sync(now: now)
        XCTAssertEqual(try entries(), [])
        XCTAssertNil(try anchor())
    }

    func testTurnOnAsksThenStartsTodayAndSyncs() async throws {
        await source.update {
            $0.needsRequest = true
            $0.added = [HealthFixtures.workout(), HealthFixtures.workout(offset: -3 * 1440)]
        }
        try await sync.turnOn(now: now)
        let today = Calendar.gregorian(timeZone: .current).startOfDay(for: now)
        XCTAssertEqual(try db.settings().healthSince, today)
        XCTAssertEqual(try entries().count, 1, "only from today on")
        let needsAccess = try await sync.needsAccess()
        XCTAssertFalse(needsAccess)
    }

    func testWhenAskingFailsItStaysOff() async throws {
        await source.update { $0.requestFails = true }
        do {
            try await sync.turnOn(now: now)
            XCTFail("The request failed")
        } catch is FakeSource.Failure {}
        XCTAssertNil(try db.settings().healthSince)
    }

    /// On a new phone, after importing a backup with Apple Health on.
    func testRequestAccessKeepsTheStartDateAndSyncs() async throws {
        try db.setHealthSync(since: since)
        await source.update {
            $0.needsRequest = true
            $0.added = [HealthFixtures.workout()]
        }
        var needsAccess = try await sync.needsAccess()
        XCTAssertTrue(needsAccess)
        try await sync.requestAccess()
        needsAccess = try await sync.needsAccess()
        XCTAssertFalse(needsAccess)
        XCTAssertEqual(try db.settings().healthSince, since)
        XCTAssertEqual(try entries().count, 1)
    }

    func testRestoreReadsTheWorkoutAgainFromHealth() async throws {
        try db.setHealthSync(since: since)
        let workout = HealthFixtures.workout()
        await source.update { $0.added = [workout] }
        try await sync.sync(now: now)
        try db.deleteExercise(id: XCTUnwrap(entries().first?.id))
        let deleted = try await db.reader.read { try DeletedWorkout.fetchAll($0) }
        let first = try XCTUnwrap(deleted.first)

        do {
            try await sync.restore(first)
            XCTFail("Health doesn't have it")
        } catch HealthSyncError.workoutNotFound {}
        XCTAssertEqual(try entries(), [])

        await source.update { $0.byID = [workout] }
        try await sync.restore(first)
        XCTAssertEqual(try entries().map(\.healthUuid), [workout.id.uuidString])
        let left = try await db.reader.read { try DeletedWorkout.fetchCount($0) }
        XCTAssertEqual(left, 0)
    }
}

extension AppDatabase {
    /// Synced exercise on every day, in the order it was recorded.
    func healthEntries() throws -> [ExerciseEntry] {
        try reader.read {
            try ExerciseEntry.filter(Column("health_uuid") != nil).order(Column("start_at"), Column("id")).fetchAll($0)
        }
    }

    func healthAnchor() throws -> String? {
        try reader.read { try String.fetchOne($0, sql: "SELECT value FROM setting WHERE key = 'health_anchor'") }
    }
}
