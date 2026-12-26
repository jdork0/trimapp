import GRDB
import XCTest
@testable import Trim

/// Stands in for Apple Health's steps. Without access it answers "no steps",
/// like the real one.
private actor FakeSteps: StepSource {
    struct Failure: Error {}
    struct Query: Equatable {
        var start: Date
        var excluded: [DateInterval]
    }

    nonisolated let isAvailable: Bool
    var needsRequest = false
    var requestFails = false
    var queryFails = false
    /// The answers without and with workout times left out.
    var all: [LocalDate: Int] = [:]
    var everyday: [LocalDate: Int] = [:]
    /// Runs once, while the next query waits for its answer.
    var duringQuery: (@Sendable () async throws -> Void)?
    private(set) var queries: [Query] = []

    init(isAvailable: Bool = true) { self.isAvailable = isAvailable }

    func update(_ change: @Sendable (isolated FakeSteps) -> Void) { change(self) }

    func needsAccessRequest() -> Bool { needsRequest }
    func requestAccess() throws {
        if requestFails { throw Failure() }
        needsRequest = false
    }
    func steps(from start: Date, to end: Date, excluding excluded: [DateInterval]) async throws -> [LocalDate: Int] {
        queries.append(Query(start: start, excluded: excluded))
        if queryFails { throw Failure() }
        let answer = excluded.isEmpty ? all : everyday
        if let change = duringQuery {
            duringQuery = nil
            try await change()
        }
        return answer
    }
}

/// Workouts that reach Health just before a step sync.
private struct FakeWorkouts: WorkoutSource {
    struct Failure: Error {}
    var added: [HealthWorkout] = []
    var fails = false
    var isAvailable: Bool { true }
    func needsAccessRequest() -> Bool { false }
    func requestAccess() {}
    func changes(since: Date, anchor: Data?) throws -> WorkoutChanges {
        if fails { throw Failure() }
        return WorkoutChanges(added: added, deleted: [], anchor: Data("a".utf8))
    }
    func workouts(ids: Set<UUID>) -> [HealthWorkout] { [] }
}

final class StepSyncTests: XCTestCase {
    private var db: AppDatabase!
    private var source: FakeSteps!
    private var sync: StepSync!
    /// Noon on 2026-12-20 where the tests run, as days follow the phone.
    private let today = LocalDate(year: 2026, month: 12, day: 20)
    private var now: Date { time(today, 12) }

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
        use(FakeSteps())
    }

    private func use(_ source: FakeSteps, workouts: FakeWorkouts = FakeWorkouts()) {
        self.source = source
        sync = StepSync(
            database: db, workouts: HealthSync(database: db, source: workouts, deviceID: { "phone" }), source: source)
    }

    private func time(_ date: LocalDate, _ hour: Int) -> Date {
        Calendar.gregorian(timeZone: .current).date(
            from: DateComponents(year: date.year, month: date.month, day: date.day, hour: hour))!
    }

    private func ago(_ days: Int) -> LocalDate { today.adding(days: -days) }

    private func rows() throws -> [LocalDate: DaySteps] {
        try db.reader.read { db in
            Dictionary(uniqueKeysWithValues: try DaySteps.fetchAll(db).map { ($0.date, $0) })
        }
    }

    private func store(_ date: LocalDate, _ steps: Int) throws {
        try db.writer.write {
            try DaySteps(date: date, steps: steps, everydaySteps: steps, kcalPerStep: 0.02).insert($0)
        }
    }

    private func clear() throws {
        try db.writer.write { try $0.execute(sql: "DELETE FROM day_steps; DELETE FROM exercise_entry") }
    }

    private func answer(_ all: [LocalDate: Int], everyday: [LocalDate: Int] = [:]) async {
        await source.update { $0.all = all; $0.everyday = everyday }
    }

    private func workout(_ date: LocalDate, from: Int, to: Int, source: String = "Garmin") -> HealthWorkout {
        HealthWorkout(
            id: UUID(), name: "Run", sourceID: source, sourceName: source, start: time(date, from),
            end: time(date, from).addingTimeInterval(Double(to - from) * 3600), timeZone: nil, kcal: 300)
    }

    private func add(_ workouts: [HealthWorkout]) throws {
        try db.writer.write { db in
            for workout in workouts {
                var entry = workout.entry
                try entry.insert(db)
            }
        }
    }

    func testDoesNothingWhenOffOrUnavailableOrNotAsked() async throws {
        await answer([today: 100])
        try await sync.sync(now: now)
        try db.setStepsSince(today)
        try db.setExerciseMode(.off)
        try await sync.sync(now: now)
        try db.setExerciseMode(.addsToBudget)
        await source.update { $0.needsRequest = true }
        try await sync.sync(now: now)
        var queries = await source.queries.count
        XCTAssertEqual(queries, 0)

        use(FakeSteps(isAvailable: false))
        try await sync.sync(now: now)
        queries = await source.queries.count
        XCTAssertEqual(queries, 0)
        XCTAssertTrue(try rows().isEmpty)
    }

    func testTurnOnStartsTodayAndStoresTheRate() async throws {
        try db.setHeight(180)
        await answer([today: 6000])
        try await sync.turnOn(now: now)
        XCTAssertEqual(try db.settings().stepsSince, today)
        let row = try XCTUnwrap(rows()[today])
        XCTAssertEqual(row.steps, 6000)
        XCTAssertEqual(row.everydaySteps, 6000)
        XCTAssertEqual(row.kcalPerStep, StepMath.kcalPerStep(weightKg: nil, heightCm: 180), accuracy: 1e-9)
        let queries = await source.queries
        XCTAssertEqual(queries, [.init(start: time(today, 0), excluded: [])], "no workouts, so one query")
    }

    func testWhenAskingFailsItStaysOff() async throws {
        await source.update { $0.requestFails = true }
        do {
            try await sync.turnOn(now: now)
            XCTFail("asking didn't fail")
        } catch {}
        XCTAssertNil(try db.settings().stepsSince)
    }

    /// Where a sync starts: 6 days ago, further back after a gap, and at the
    /// start day with nothing stored, however long ago.
    func testRange() throws {
        func from() throws -> LocalDate? { try db.stepSyncState(now: now)?.from }
        try db.setStepsSince(ago(20))
        XCTAssertEqual(try from(), ago(20))
        try store(ago(12), 100)
        XCTAssertEqual(try from(), ago(12))
        try store(ago(1), 100)
        XCTAssertEqual(try from(), ago(6))
        try db.setStepsSince(ago(3))
        XCTAssertEqual(try from(), ago(3), "nothing stored in the days before it")
        try db.setStepsSince(today.adding(days: 1))
        XCTAssertNil(try from(), "the phone moved to an earlier time zone")
    }

    /// Recent days that have a row are still recalculated, and days without
    /// one don't get one.
    func testOffAndOnAgain() async throws {
        try store(ago(10), 100)
        try store(ago(2), 100)
        try db.setStepsSince(today)
        XCTAssertEqual(try db.stepSyncState(now: now)?.from, ago(2))
        await answer([ago(2): 900, ago(1): 800, today: 700])
        try await sync.sync(now: now)
        XCTAssertEqual(try rows().mapValues(\.steps), [ago(10): 100, ago(2): 900, today: 700])
    }

    func testAMissingDayOrAFailedQueryChangesNothing() async throws {
        try db.setStepsSince(ago(1))
        try store(ago(1), 5000)
        try await sync.sync(now: now)
        XCTAssertEqual(try rows()[ago(1)]?.steps, 5000)
        await answer([today: 10])
        try await sync.sync(now: now)
        XCTAssertEqual(try rows().mapValues(\.steps), [ago(1): 5000, today: 10])

        await source.update { $0.queryFails = true; $0.all = [LocalDate(year: 2026, month: 12, day: 20): 99] }
        do {
            try await sync.sync(now: now)
            XCTFail("the query didn't fail")
        } catch {}
        XCTAssertEqual(try rows()[today]?.steps, 10)
    }

    /// Uncounted and deleted workouts are left out too, and one that ends
    /// after midnight is left out of both days. Typed exercise has no times.
    func testLeavesOutEveryWorkoutTrimHas() async throws {
        try db.setStepsSince(today)
        let late = workout(ago(1), from: 23, to: 25)
        let run = workout(today, from: 8, to: 9)
        let same = workout(today, from: 8, to: 9, source: "Fitness")
        let deleted = workout(today, from: 10, to: 11)
        try add([late, run, same, deleted, workout(ago(1), from: 8, to: 9)])
        try db.addExercise(date: today, description: "Swim", kcal: 100)
        let id = try XCTUnwrap(db.healthEntries().first { $0.healthUuid == deleted.id.uuidString }?.id)
        try db.deleteExercise(id: id)

        await answer([today: 9000], everyday: [today: 4000])
        try await sync.sync(now: now)
        let queries = await source.queries
        XCTAssertEqual(queries.map(\.excluded), [[], [late, run, deleted].map { DateInterval(start: $0.start, end: $0.end) }])
        XCTAssertEqual(try rows()[today]?.everydaySteps, 4000)
        XCTAssertEqual(try rows()[today]?.workoutSteps, 5000)
    }

    /// With nothing left after the workouts, every step was in one.
    func testATotalWithoutAFilteredAnswerHasNoEverydaySteps() async throws {
        try db.setStepsSince(today)
        try store(today, 8000)
        try add([workout(today, from: 8, to: 9)])
        await answer([today: 8000])
        try await sync.sync(now: now)
        XCTAssertEqual(try rows()[today]?.steps, 8000)
        XCTAssertEqual(try rows()[today]?.everydaySteps, 0)
    }

    func testAFilteredAnswerAboveTheTotalIsCutToIt() async throws {
        try db.setStepsSince(today)
        try add([workout(today, from: 8, to: 9)])
        await answer([today: 500], everyday: [today: 520])
        try await sync.sync(now: now)
        XCTAssertEqual(try rows()[today]?.everydaySteps, 500)
    }

    func testWorkoutsSyncFirstAndMayFail() async throws {
        let run = workout(today, from: 8, to: 9)
        use(FakeSteps(), workouts: FakeWorkouts(added: [run]))
        try db.setHealthSync(since: time(today, 0))
        try db.setStepsSince(today)
        await answer([today: 9000], everyday: [today: 4000])
        try await sync.sync(now: now)
        XCTAssertEqual(try rows()[today]?.everydaySteps, 4000)

        use(FakeSteps(), workouts: FakeWorkouts(fails: true))
        await answer([today: 9500], everyday: [today: 4500])
        try await sync.sync(now: now)
        XCTAssertEqual(try rows()[today]?.everydaySteps, 4500)
    }

    /// The result no longer fits: a workout arrived, another sync stored the
    /// day, or steps were turned off.
    func testAResultForAnOlderStateIsDropped() async throws {
        let db = self.db!, today = self.today
        let run = workout(today, from: 8, to: 9)
        let changes: [@Sendable () throws -> Void] = [
            { try db.writer.write { var entry = run.entry; try entry.insert($0) } },
            { try db.writer.write { try DaySteps(date: today, steps: 1, everydaySteps: 1, kcalPerStep: 1).insert($0) } },
            { try db.setExerciseMode(.off) },
            { try db.setStepsSince(nil) },
        ]
        for (index, change) in changes.enumerated() {
            try clear()
            try db.setExerciseMode(.addsToBudget)
            try db.setStepsSince(today)
            use(FakeSteps())
            await source.update { $0.all = [today: 9000]; $0.duringQuery = change }
            try await sync.sync(now: now)
            XCTAssertNotEqual(try rows()[today]?.steps, 9000, "change \(index)")
        }
    }

    /// A sync that is overtaken by a later one doesn't replace its newer steps.
    func testAnOvertakenSyncIsDropped() async throws {
        try db.setStepsSince(today)
        try store(today, 100)
        let sync = self.sync!, source = self.source!, today = self.today, now = self.now
        await source.update {
            $0.all = [today: 200]
            $0.duringQuery = {
                await source.update { $0.all = [today: 300] }
                try await sync.sync(now: now)
            }
        }
        try await sync.sync(now: now)
        let queries = await source.queries.count
        XCTAssertEqual(queries, 2)
        XCTAssertEqual(try rows()[today]?.steps, 300)
    }

    func testEachDayUsesTheWeightOfTheTime() async throws {
        try db.setHeight(180)
        try db.setWeightEnabled(true)
        try db.addWeighIn(weight: 90, bodyFat: nil, takenAt: time(ago(4), 8), now: now)
        try db.addWeighIn(weight: 80, bodyFat: nil, takenAt: time(today, 8), now: now)
        try db.setStepsSince(ago(4))
        await answer([ago(4): 6000, today: 6000])
        try await sync.sync(now: now)
        let rows = try rows()
        XCTAssertEqual(
            try XCTUnwrap(rows[ago(4)]).kcalPerStep, StepMath.kcalPerStep(weightKg: 90, heightCm: 180), accuracy: 1e-9)
        XCTAssertEqual(
            try XCTUnwrap(rows[today]).kcalPerStep, StepMath.kcalPerStep(weightKg: 80, heightCm: 180), accuracy: 1e-9)
    }

    /// On a new phone, after importing a backup with steps on.
    func testRequestAccessKeepsTheStartDayAndSyncs() async throws {
        // These use the time now.
        let today = LocalDate.today(now: .now), since = today.adding(days: -2)
        await source.update { $0.needsRequest = true; $0.all = [today: 700] }
        var needsAccess = try await sync.needsAccess()
        XCTAssertFalse(needsAccess, "steps are off")
        try db.setStepsSince(since)
        needsAccess = try await sync.needsAccess()
        XCTAssertTrue(needsAccess)
        try await sync.requestAccess()
        needsAccess = try await sync.needsAccess()
        XCTAssertFalse(needsAccess)
        XCTAssertEqual(try db.settings().stepsSince, since)
        XCTAssertEqual(try rows()[today]?.steps, 700)
    }

    /// An import replaces everything while Health is being asked.
    func testAnImportMidSyncDropsTheResult() async throws {
        try db.setStepsSince(today)
        try add([workout(today, from: 8, to: 9)])
        let other = try AppDatabase.inMemory()
        try other.setStepsSince(today)
        let db = self.db!, today = self.today
        await source.update {
            $0.all = [today: 9000]
            $0.duringQuery = { try other.writer.backup(to: db.writer) }
        }
        try await sync.sync(now: now)
        XCTAssertTrue(try rows().isEmpty)
    }
}
