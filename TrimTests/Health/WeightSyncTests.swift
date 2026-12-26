import GRDB
import XCTest
@testable import Trim

/// Stands in for Apple Health. Like the real one, it answers "no readings"
/// for a kind without access.
private actor FakeSource: WeightSource {
    struct Failure: Error {}
    struct Query: Equatable {
        var kind: WeightKind
        var anchor: Data?
    }

    nonisolated let isAvailable: Bool
    var needsRequest = false
    var requestFails = false
    var refused: Set<WeightKind> = []
    var failing: Set<WeightKind> = []
    /// Of both kinds.
    var added: [HealthReading] = []
    var deleted: [UUID] = []
    var byID: [HealthReading] = []
    private(set) var queries: [Query] = []
    /// Runs while a query is under way.
    var duringQuery: (@Sendable () throws -> Void)?

    init(isAvailable: Bool = true) { self.isAvailable = isAvailable }

    func update(_ change: @Sendable (isolated FakeSource) -> Void) { change(self) }

    func needsAccessRequest() -> Bool { needsRequest }
    func requestAccess() throws {
        if requestFails { throw Failure() }
        needsRequest = false
    }
    func changes(of kind: WeightKind, anchor: Data?) throws -> ReadingChanges {
        queries.append(Query(kind: kind, anchor: anchor))
        if failing.contains(kind) { throw Failure() }
        try duringQuery?()
        return ReadingChanges(
            added: refused.contains(kind) ? [] : added.filter { $0.kind == kind },
            deleted: refused.contains(kind) ? [] : deleted, anchor: Data("anchor\(queries.count)".utf8))
    }
    func readings(of kind: WeightKind, ids: Set<UUID>) -> [HealthReading] {
        byID.filter { $0.kind == kind && ids.contains($0.id) }
    }
}

final class WeightSyncTests: XCTestCase {
    private var db: AppDatabase!
    private var source: FakeSource!
    private var sync: WeightSync!
    private let now = HealthFixtures.start.addingTimeInterval(3600)
    private let weight = HealthFixtures.reading(value: 82.4)
    private let bodyFat = HealthFixtures.reading(kind: .bodyFat, value: 21.3)

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
        use(FakeSource())
    }

    private func use(_ source: FakeSource, device: String? = "phone") {
        self.source = source
        sync = WeightSync(database: db, source: source, deviceID: { device })
    }

    /// Turns on Weight and its Apple Health switch.
    private func turnOn() throws {
        try db.setWeightEnabled(true)
        try db.setWeightHealth(true)
    }

    private func anchor(_ kind: WeightKind) throws -> String? {
        try db.reader.read {
            try String.fetchOne($0, sql: "SELECT value FROM setting WHERE key = ?", arguments: [kind.anchorKey.rawValue])
        }
    }

    private func uuids() throws -> [String?] { try db.weightReadings().map(\.healthUuid) }

    /// The anchors `kind` was queried with, in order.
    private func anchors(_ kind: WeightKind) async -> [Data?] {
        await source.queries.filter { $0.kind == kind }.map(\.anchor)
    }

    private func assertSyncFails(file: StaticString = #filePath, line: UInt = #line) async throws {
        do {
            try await sync.sync(now: now)
            XCTFail("The query failed", file: file, line: line)
        } catch is FakeSource.Failure {}
    }

    // MARK: Syncing

    func testEachKindIsCopiedWithItsOwnBookmark() async throws {
        try turnOn()
        await source.update { [weight, bodyFat] in $0.added = [weight, bodyFat] }
        try await sync.sync(now: now)
        let weighIns = try db.weighIns()
        XCTAssertEqual(weighIns.count, 1)
        XCTAssertEqual(weighIns.first?.weight?.value, 82.4)
        XCTAssertEqual(weighIns.first?.bodyFat?.value, 21.3)
        XCTAssertEqual(weighIns.first?.weight?.createdAt, now.timeIntervalSince1970)
        XCTAssertEqual(try anchor(.weight), HealthBookmark.encode(Data("anchor1".utf8), device: "phone"))
        XCTAssertEqual(try anchor(.bodyFat), HealthBookmark.encode(Data("anchor2".utf8), device: "phone"))

        try await sync.sync(now: now)
        XCTAssertEqual(try db.weighIns(), weighIns, "a second sync adds nothing")
        let queries = await source.queries
        XCTAssertEqual(queries, [
            .init(kind: .weight, anchor: nil), .init(kind: .bodyFat, anchor: nil),
            .init(kind: .weight, anchor: Data("anchor1".utf8)), .init(kind: .bodyFat, anchor: Data("anchor2".utf8)),
        ])
    }

    func testDoesNothingWhenOffOrUnavailableOrNotAsked() async throws {
        await source.update { [weight] in $0.added = [weight] }
        func assertNoQuery(_ message: String) async throws {
            try await sync.sync(now: now)
            let count = await source.queries.count
            XCTAssertEqual(count, 0, message)
        }
        try await assertNoQuery("both off")
        try db.setWeightEnabled(true)
        try await assertNoQuery("Apple Health off")
        try db.setWeightHealth(true)
        try db.setWeightEnabled(false)
        try await assertNoQuery("Weight off")

        try db.setWeightEnabled(true)
        await source.update { $0.needsRequest = true }
        try await assertNoQuery("access never requested")

        use(FakeSource(isAvailable: false))
        try await assertNoQuery("no Apple Health")
        XCTAssertEqual(try db.weightReadings(), [])
    }

    func testAnEmptyAnswerDeletesNothingAndKeepsTheBookmark() async throws {
        try turnOn()
        try await sync.sync(now: now)
        XCTAssertNil(try anchor(.weight), "nothing seen yet")

        await source.update { [weight] in $0.added = [weight] }
        try await sync.sync(now: now)
        let saved = try XCTUnwrap(anchor(.weight))
        await source.update { $0.added = [] }
        try await sync.sync(now: now)
        XCTAssertEqual(try uuids(), [weight.id.uuidString])
        XCTAssertEqual(try anchor(.weight), saved)
    }

    func testBodyFatAllowedLaterBringsItsHistory() async throws {
        try turnOn()
        await source.update { [weight, bodyFat] in
            $0.added = [weight, bodyFat]
            $0.refused = [.bodyFat]
        }
        try await sync.sync(now: now)
        XCTAssertEqual(try uuids(), [weight.id.uuidString])
        XCTAssertNil(try anchor(.bodyFat))

        await source.update { $0.refused = [] }
        try await sync.sync(now: now)
        XCTAssertEqual(try db.weighIns().first?.bodyFat?.value, 21.3)
        let asked = await anchors(.bodyFat)
        XCTAssertEqual(asked, [nil, nil], "read from the start")
    }

    func testAnErrorInOneKindLeavesTheOtherWorking() async throws {
        for (failing, working) in [(WeightKind.weight, bodyFat), (.bodyFat, weight)] {
            db = try AppDatabase.inMemory()
            use(FakeSource())
            try turnOn()
            await source.update { [weight, bodyFat] in
                $0.added = [weight, bodyFat]
                $0.failing = [failing]
            }
            try await assertSyncFails()
            XCTAssertEqual(try uuids(), [working.id.uuidString])
            XCTAssertNil(try anchor(failing))
            XCTAssertNotNil(try anchor(working.kind))

            await source.update { $0.failing = [] }
            try await sync.sync(now: now)
            XCTAssertEqual(try db.weightReadings().count, 2, "tried again")
        }
    }

    func testBadReadingsAreSkippedAndTheRestAdded() async throws {
        try turnOn()
        await source.update { [now] in
            func ahead(_ seconds: Double) -> Double { now.timeIntervalSince(HealthFixtures.start) + seconds }
            $0.added = [
                HealthFixtures.reading(value: 0, offset: 1), HealthFixtures.reading(value: 81, offset: 10),
                HealthFixtures.reading(value: 351, offset: 20),
                HealthFixtures.reading(value: 82, offset: ahead(60)),
                HealthFixtures.reading(value: 83, offset: ahead(3600)),
                HealthFixtures.reading(value: 84, offset: ahead(3601)),
                HealthFixtures.reading(value: 85, offset: ahead(7200)),
                HealthFixtures.reading(kind: .bodyFat, value: 0.2),
                HealthFixtures.reading(kind: .bodyFat, value: 20),
            ]
        }
        try await sync.sync(now: now)
        XCTAssertEqual(try db.weightReadings().map(\.value), [81, 82, 83, 20])
    }

    func testADeletionInHealthLeavesTrim() async throws {
        try turnOn()
        await source.update { [weight] in $0.added = [weight] }
        try await sync.sync(now: now)
        await source.update { [weight] in
            $0.added = []
            $0.deleted = [weight.id]
        }
        try await sync.sync(now: now)
        XCTAssertEqual(try db.weightReadings(), [])
    }

    // MARK: Switches and phones

    func testTurningHealthOffAndOnReadsEverythingAgain() async throws {
        try turnOn()
        let other = HealthFixtures.reading(value: 81, offset: 3000)
        await source.update { [weight, bodyFat] in $0.added = [weight, bodyFat, other] }
        try await sync.sync(now: now)
        try db.deleteWeighIn(XCTUnwrap(db.weighIns().first))
        let live = try db.weightReadings()
        XCTAssertEqual(live.count, 2)

        try db.setWeightHealth(false)
        XCTAssertNil(try anchor(.weight))
        XCTAssertNil(try anchor(.bodyFat))
        try await sync.turnOn(now: now)
        for kind in WeightKind.allCases {
            let asked = await anchors(kind)
            XCTAssertEqual(asked, [nil, nil], kind.rawValue)
        }
        XCTAssertEqual(try db.weightReadings(), live)
        XCTAssertEqual(try db.deletedReadings().map(\.healthUuid), [other.id.uuidString])
    }

    func testTurningWeightOffAndOnKeepsTheBookmarks() async throws {
        try turnOn()
        await source.update { [weight, bodyFat] in $0.added = [weight, bodyFat] }
        try await sync.sync(now: now)
        try db.setWeightEnabled(false)
        try db.setWeightEnabled(true)
        try await sync.sync(now: now)
        let asked = [await anchors(.weight).last, await anchors(.bodyFat).last]
        XCTAssertEqual(asked, [Data("anchor1".utf8), Data("anchor2".utf8)])
    }

    func testABookmarkFromAnotherPhoneIsIgnored() async throws {
        try turnOn()
        await source.update { [weight] in $0.added = [weight] }
        try await sync.sync(now: now)

        use(FakeSource(), device: "new phone")
        let moved = HealthFixtures.reading(value: 82.4)
        await source.update { $0.added = [moved] }
        try await sync.sync(now: now)
        let asked = await anchors(.weight)
        XCTAssertEqual(asked, [nil])
        XCTAssertEqual(try uuids(), [moved.id.uuidString], "the same reading with a new ID")
        XCTAssertEqual(try anchor(.weight)?.hasPrefix("new phone:"), true)
    }

    func testWithNoPhoneIDTheStoredBookmarkStays() async throws {
        try turnOn()
        await source.update { [weight] in $0.added = [weight] }
        try await sync.sync(now: now)
        let saved = try XCTUnwrap(anchor(.weight))

        use(FakeSource(), device: nil)
        let other = HealthFixtures.reading(offset: 60)
        await source.update { [weight] in $0.added = [weight, other] }
        try await sync.sync(now: now)
        let asked = await anchors(.weight)
        XCTAssertEqual(asked, [nil])
        XCTAssertEqual(try uuids(), [weight.id.uuidString, other.id.uuidString])
        XCTAssertEqual(try anchor(.weight), saved)
    }

    func testAResultThatArrivesAfterTurningOffIsDropped() async throws {
        for turnOff in [
            { @Sendable (db: AppDatabase) in try db.setWeightHealth(false) },
            { @Sendable (db: AppDatabase) in try db.setWeightEnabled(false) },
        ] {
            let database = try AppDatabase.inMemory()
            db = database
            use(FakeSource())
            try turnOn()
            await source.update { [weight, bodyFat] in
                $0.added = [weight, bodyFat]
                $0.duringQuery = { try turnOff(database) }
            }
            try await sync.sync(now: now)
            XCTAssertEqual(try db.weightReadings(), [])
            XCTAssertNil(try anchor(.weight))
            let count = await source.queries.count
            XCTAssertEqual(count, 1, "body fat isn't asked for")
        }
    }

    func testSyncsWithExerciseOff() async throws {
        try db.setExerciseMode(.off)
        try turnOn()
        await source.update { [weight] in $0.added = [weight] }
        try await sync.sync(now: now)
        XCTAssertEqual(try uuids(), [weight.id.uuidString])
    }

    /// WG9: body fat is copied while it is hidden.
    func testHiddenBodyFatIsStillCopied() async throws {
        try turnOn()
        XCTAssertFalse(try db.settings().bodyFatEnabled)
        await source.update { [weight, bodyFat] in $0.added = [weight, bodyFat] }
        try await sync.sync(now: now)
        try db.setBodyFatEnabled(true)
        XCTAssertEqual(try db.weighIns().first?.bodyFat?.value, 21.3)
    }

    // MARK: Access

    func testTurnOnAsksThenSyncs() async throws {
        try db.setWeightEnabled(true)
        await source.update { [weight] in
            $0.needsRequest = true
            $0.added = [weight]
        }
        try await sync.turnOn(now: now)
        XCTAssertTrue(try db.settings().weightHealth)
        XCTAssertEqual(try uuids(), [weight.id.uuidString])
    }

    func testTurnOnStaysOnWhenTheFirstSyncFails() async throws {
        try db.setWeightEnabled(true)
        await source.update { $0.failing = [.weight, .bodyFat] }
        try await sync.turnOn(now: now)
        XCTAssertTrue(try db.settings().weightHealth)
    }

    func testWhenAskingFailsItStaysOff() async throws {
        try db.setWeightEnabled(true)
        await source.update { $0.requestFails = true }
        do {
            try await sync.turnOn(now: now)
            XCTFail("The request failed")
        } catch is FakeSource.Failure {}
        XCTAssertFalse(try db.settings().weightHealth)
    }

    /// On a new phone, after importing a backup with both switches on.
    func testRequestAccessSyncs() async throws {
        await source.update { [weight] in
            $0.needsRequest = true
            $0.added = [weight]
        }
        func assertNeedsAccess(_ expected: Bool, _ message: String) async throws {
            let needsAccess = try await sync.needsAccess()
            XCTAssertEqual(needsAccess, expected, message)
        }
        try await assertNeedsAccess(false, "both off")
        try db.setWeightEnabled(true)
        try await assertNeedsAccess(false, "Apple Health off")
        try db.setWeightHealth(true)
        try await assertNeedsAccess(true, "both on")
        try db.setWeightEnabled(false)
        try await assertNeedsAccess(false, "Weight off")

        try db.setWeightEnabled(true)
        try await sync.requestAccess()
        try await assertNeedsAccess(false, "asked")
        let queried = await source.queries.count
        XCTAssertEqual(queried, 2, "synced both kinds")
    }

    // MARK: Restoring

    func testRestoreBringsBackWhatHealthStillHas() async throws {
        try turnOn()
        await source.update { [weight, bodyFat] in $0.added = [weight, bodyFat] }
        try await sync.sync(now: now)
        try db.deleteWeighIn(XCTUnwrap(db.weighIns().first))
        let deleted = try XCTUnwrap(DeletedWeighIn.group(db.deletedReadings()).first)

        do {
            try await sync.restore(deleted)
            XCTFail("Health has neither")
        } catch WeightSyncError.readingNotFound {}
        XCTAssertEqual(try db.weightReadings(), [])

        await source.update { [weight] in $0.byID = [weight] }
        try await sync.restore(deleted)
        XCTAssertEqual(try uuids(), [weight.id.uuidString])
        XCTAssertEqual(try db.deletedReadings().map(\.kind), [.bodyFat], "not found, so still deleted")

        await source.update { [bodyFat] in $0.byID = [bodyFat] }
        try await sync.restore(XCTUnwrap(DeletedWeighIn.group(db.deletedReadings()).first))
        XCTAssertEqual(try db.weighIns().map { $0.bodyFat?.value }, [21.3], "joined again")
        XCTAssertEqual(try db.deletedReadings(), [])
    }
}
