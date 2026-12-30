import GRDB
import XCTest
@testable import Trim

final class WeightDatabaseTests: XCTestCase {
    private var db: AppDatabase!
    /// 2026-12-08 18:00 UTC.
    private let start = HealthFixtures.start
    private let now = HealthFixtures.start.addingTimeInterval(86_400)
    private let utc = HealthFixtures.utc
    private let day = LocalDate(year: 2026, month: 12, day: 8)

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
    }

    // MARK: Helpers

    @discardableResult
    private func add(_ weight: Double, bodyFat: Double? = nil, minutes: Double = 0) throws -> WeighIn {
        try db.addWeighIn(
            weight: weight, bodyFat: bodyFat, takenAt: start.addingTimeInterval(minutes * 60), now: now, timeZone: utc)
    }

    private func onlyWeighIn(file: StaticString = #filePath, line: UInt = #line) throws -> WeighIn {
        let weighIns = try db.weighIns()
        XCTAssertEqual(weighIns.count, 1, file: file, line: line)
        return try XCTUnwrap(weighIns.first, file: file, line: line)
    }

    private func assertThrows(
        _ expected: AppDatabaseError, file: StaticString = #filePath, line: UInt = #line, _ body: () throws -> Void
    ) {
        XCTAssertThrowsError(try body(), file: file, line: line) {
            XCTAssertEqual($0 as? AppDatabaseError, expected, file: file, line: line)
        }
    }

    /// Turns on Weight and its Apple Health switch.
    private func turnOnHealth() throws {
        try db.setWeightEnabled(true)
        try db.setWeightHealth(true)
    }

    /// Applies one sync of `kind`, turning Weight on first.
    private func sync(
        _ readings: [HealthReading], kind: WeightKind = .weight, deleted: [UUID] = [], now: Date? = nil
    ) throws {
        try turnOnHealth()
        let state = try XCTUnwrap(db.weightSyncState(for: kind))
        XCTAssertTrue(try db.applyWeightChanges(
            readings, kind: kind, deleted: deleted, newAnchor: nil, expected: state, now: now ?? self.now))
    }

    private func newID(_ reading: HealthReading) -> HealthReading {
        var copy = reading
        copy.id = UUID()
        return copy
    }

    // MARK: Version 13

    func testV13KeepsEveryRow() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v12")
        try queue.write {
            try $0.execute(sql: """
                INSERT INTO food (id, name, source, basis, kcal, created_at, updated_at, listed)
                    VALUES (1, 'Oats', 'manual', 'g', 380, 1, 1, 1);
                INSERT INTO portion (food_id, label, amount, sort_order) VALUES (1, '1 cup', 80, 0);
                INSERT INTO log_entry (date, slot, created_at, kind, food_id, name, source, basis, kcal, quantity, unit)
                    VALUES ('2026-12-07', 'breakfast', 2, 'food', 1, 'Oats', 'manual', 'g', 380, 50, 'base');
                INSERT INTO meal (id, name, created_at, updated_at) VALUES (1, 'Porridge', 3, 3);
                INSERT INTO meal_item (meal_id, food_id, quantity, unit, basis, sort_order)
                    VALUES (1, 1, 50, 'base', 'g', 0);
                INSERT INTO exercise_entry (date, description, kcal, created_at) VALUES ('2026-12-07', 'Run', 300, 5);
                INSERT INTO drink_entry (date, created_at, type, subtype, abv, volume_ml, count, kcal, carbs)
                    VALUES ('2026-12-07', 6, 'beer', 'regular', 5, 341, 1, 150, 12);
                INSERT INTO goal_change (effective_date, goal_kcal) VALUES ('2026-12-01', 2000);
                INSERT INTO health_deleted (health_uuid, date, description, source_name, start_at, end_at)
                    VALUES ('A', '2026-12-07', 'HIIT', 'Fitness', 7, 8);
                INSERT INTO setting (key, value) VALUES ('health_since', '100');
                """)
        }
        // v17 adds columns to `meal`; the ones from before are compared.
        let columns = try queue.read { db in
            try Dictionary(uniqueKeysWithValues: String.fetchAll(
                db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'"
            ).map { ($0, try db.columns(in: $0).map(\.name).joined(separator: ", ")) })
        }
        func allRows() throws -> [String: [Row]] {
            try queue.read { db in
                let tables = try String.fetchAll(db, sql: """
                    SELECT name FROM sqlite_master WHERE type = 'table'
                        AND name NOT IN ('grdb_migrations', 'weight_reading', 'weight_deleted', 'macro_goal_change',
                            'day_steps', 'everyday_day', 'sqlite_sequence')
                    """)
                return try Dictionary(uniqueKeysWithValues: tables.map {
                    ($0, try Row.fetchAll(db, sql: "SELECT \(columns[$0] ?? "*") FROM \($0) ORDER BY 1"))
                })
            }
        }
        let before = try allRows()
        XCTAssertEqual(before.count, 11)
        XCTAssertFalse(before.contains { $0.value.isEmpty })

        try Migrations.migrator.migrate(queue)
        XCTAssertEqual(try allRows(), before)
        try queue.read {
            XCTAssertEqual(try WeightReading.fetchCount($0), 0)
            XCTAssertEqual(try DeletedReading.fetchCount($0), 0)
            // v15's, v16's and v17's tables also start empty.
            XCTAssertEqual(try MacroGoalHistory.fetch($0).changes, [])
            XCTAssertEqual(try DaySteps.fetchCount($0), 0)
            XCTAssertEqual(try Int.fetchOne($0, sql: "SELECT count(*) FROM everyday_day"), 0)
            XCTAssertEqual(try Meal.fetchAll($0).map(\.everydaySlot), [nil])
        }
    }

    func testADeletedRowsIDIsNotUsedAgain() throws {
        let first = try add(80)
        try db.deleteWeighIn(first)
        XCTAssertNotEqual(try add(81).weight?.id, first.weight?.id)
    }

    // MARK: Typed weigh-ins

    func testAddingStoresTheMinuteTheDayAndTheOffset() throws {
        let toronto = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        // 02:00:40 UTC on Dec 9 is still Dec 8 in Toronto.
        let added = try db.addWeighIn(
            weight: 82.45, bodyFat: 21.3, takenAt: start.addingTimeInterval(8 * 3600 + 40), now: now, timeZone: toronto)
        let stored = try onlyWeighIn()
        XCTAssertEqual(stored, added)
        for reading in [try XCTUnwrap(stored.weight), try XCTUnwrap(stored.bodyFat)] {
            XCTAssertEqual(reading.takenAt, start.timeIntervalSince1970 + 8 * 3600)
            XCTAssertEqual(reading.date, day)
            XCTAssertEqual(reading.utcOffset, -5 * 3600)
            XCTAssertEqual(reading.createdAt, now.timeIntervalSince1970)
            XCTAssertFalse(reading.isSynced)
            XCTAssertNil(reading.sourceId)
        }
        XCTAssertEqual(stored.weight?.value, 82.45, "not rounded")
        XCTAssertEqual(stored.bodyFat?.value, 21.3)
    }

    func testAddingChecksTheLimitsAndTheTime() throws {
        assertThrows(.weightOutOfRange) { try add(805) }
        assertThrows(.weightOutOfRange) { try add(19.9) }
        assertThrows(.weightOutOfRange) { try add(.nan) }
        assertThrows(.bodyFatOutOfRange) { try add(80, bodyFat: 0.5) }
        assertThrows(.bodyFatOutOfRange) { try add(80, bodyFat: 76) }
        assertThrows(.readingInFuture) {
            _ = try db.addWeighIn(weight: 80, bodyFat: nil, takenAt: now.addingTimeInterval(60), now: now, timeZone: utc)
        }
        XCTAssertEqual(try db.weighIns(), [])

        try add(20, bodyFat: 1)
        try add(350, bodyFat: 75, minutes: 1)
        try db.addWeighIn(weight: 80, bodyFat: nil, takenAt: now, now: now, timeZone: utc)
        XCTAssertEqual(try db.weighIns().count, 3)
    }

    func testOneTypedWeighInPerMinute() throws {
        try add(80)
        assertThrows(.readingTimeTaken) { try add(81) }
        assertThrows(.readingTimeTaken) { try add(81, minutes: 0.9) }
        try add(81, minutes: 1)

        // A reading from Health at the same time doesn't count.
        try sync([HealthFixtures.reading(offset: 120)])
        try add(82, minutes: 2)
        XCTAssertEqual(try db.weighIns().count, 4)
    }

    func testEditingTheValuesKeepsTheTime() throws {
        try add(82.4, bodyFat: 21.3)
        let opened = try onlyWeighIn()
        let later = now.addingTimeInterval(500)
        try db.updateWeighIn(opened, weight: 82.1, bodyFat: .set(21), takenAt: start.addingTimeInterval(20), now: later)

        var expected = opened
        expected.weight?.value = 82.1
        expected.bodyFat?.value = 21
        XCTAssertEqual(try onlyWeighIn(), expected, "same rows, day, time and created_at")
    }

    func testEditingBodyFat() throws {
        try add(82.4)
        let later = now.addingTimeInterval(500)
        try db.updateWeighIn(try onlyWeighIn(), weight: 82.4, bodyFat: .keep, takenAt: start, now: later)
        XCTAssertNil(try onlyWeighIn().bodyFat)
        try db.updateWeighIn(try onlyWeighIn(), weight: 82.4, bodyFat: .remove, takenAt: start, now: later)
        XCTAssertNil(try onlyWeighIn().bodyFat)

        try db.updateWeighIn(try onlyWeighIn(), weight: 82.4, bodyFat: .set(21), takenAt: start, now: later)
        var weighIn = try onlyWeighIn()
        XCTAssertEqual(weighIn.bodyFat?.value, 21)
        XCTAssertEqual(weighIn.bodyFat?.createdAt, later.timeIntervalSince1970, "a new row")
        XCTAssertEqual(weighIn.weight?.createdAt, now.timeIntervalSince1970)

        // Hidden body fat keeps its value and moves with the time.
        let moved = start.addingTimeInterval(-86_400)
        try db.updateWeighIn(weighIn, weight: 82, bodyFat: .keep, takenAt: moved, now: later)
        weighIn = try onlyWeighIn()
        XCTAssertEqual(weighIn.weight?.value, 82)
        XCTAssertEqual(weighIn.bodyFat?.value, 21)
        for reading in [weighIn.weight, weighIn.bodyFat] {
            XCTAssertEqual(reading?.takenAt, moved.timeIntervalSince1970)
            XCTAssertEqual(reading?.date, day.adding(days: -1))
        }

        try db.updateWeighIn(weighIn, weight: 82, bodyFat: .remove, takenAt: moved, now: later)
        XCTAssertNil(try onlyWeighIn().bodyFat)
    }

    func testEditingChecksTheValuesAndTheTime() throws {
        try add(80, bodyFat: 20)
        let opened = try onlyWeighIn()
        try add(81, minutes: 5)
        let before = try db.weighIns()
        func edit(
            _ weight: Double = 80, _ bodyFat: AppDatabase.BodyFatEdit = .keep, minutes: Double = 0
        ) throws {
            try db.updateWeighIn(
                opened, weight: weight, bodyFat: bodyFat, takenAt: start.addingTimeInterval(minutes * 60), now: now)
        }
        assertThrows(.weightOutOfRange) { try edit(805) }
        assertThrows(.bodyFatOutOfRange) { try edit(80, .set(0)) }
        assertThrows(.readingInFuture) { try edit(minutes: 24 * 60 + 1) }
        assertThrows(.readingTimeTaken) { try edit(minutes: 5.5) }
        XCTAssertEqual(try db.weighIns(), before)
        XCTAssertNoThrow(try edit(minutes: 4))
    }

    /// Added at 23:30 in Toronto and corrected from another time zone, as the
    /// form's times are always in the stored offset.
    func testAnEditWorksOutTheDayInTheStoredOffset() throws {
        let toronto = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        let lateEvening = start.addingTimeInterval(10.5 * 3600)
        try db.addWeighIn(weight: 80, bodyFat: 20, takenAt: lateEvening, now: now, timeZone: toronto)
        XCTAssertEqual(try onlyWeighIn().date, day)

        try db.updateWeighIn(
            try onlyWeighIn(), weight: 80, bodyFat: .keep, takenAt: lateEvening.addingTimeInterval(-1800), now: now)
        XCTAssertEqual(try onlyWeighIn().date, day, "23:00 in Toronto, already Dec 9 in UTC")

        try db.updateWeighIn(
            try onlyWeighIn(), weight: 80, bodyFat: .keep, takenAt: lateEvening.addingTimeInterval(1800), now: now)
        let weighIn = try onlyWeighIn()
        XCTAssertEqual(weighIn.date, day.adding(days: 1), "midnight in Toronto")
        XCTAssertEqual(weighIn.weight?.utcOffset, -5 * 3600)
        XCTAssertEqual(weighIn.bodyFat?.utcOffset, -5 * 3600)
    }

    func testEditingADeletedOrSyncedWeighInFails() throws {
        let opened = try add(80)
        try db.deleteWeighIn(opened)
        assertThrows(.notFound) {
            try db.updateWeighIn(opened, weight: 81, bodyFat: .set(20), takenAt: start, now: now)
        }
        XCTAssertEqual(try db.weighIns(), [])

        try sync([HealthFixtures.reading()])
        let synced = try onlyWeighIn()
        assertThrows(.readingFromHealth) {
            try db.updateWeighIn(synced, weight: 81, bodyFat: .keep, takenAt: start, now: now)
        }
        XCTAssertEqual(try onlyWeighIn(), synced)
    }

    // MARK: Sync

    func testReadingsAreAddedOnceEvenWithNewIDs() throws {
        let weight = HealthFixtures.reading(value: 82.4)
        let bodyFat = HealthFixtures.reading(kind: .bodyFat, value: 21.3, offset: 0.5)
        try sync([weight])
        try sync([bodyFat], kind: .bodyFat)
        let first = try onlyWeighIn()
        let row = try XCTUnwrap(first.weight)
        XCTAssertEqual(row.value, 82.4)
        XCTAssertEqual(row.date, day)
        XCTAssertEqual(row.utcOffset, 0)
        XCTAssertEqual(row.takenAt, start.timeIntervalSince1970)
        XCTAssertEqual(row.createdAt, now.timeIntervalSince1970)
        XCTAssertEqual(row.healthUuid, weight.id.uuidString)
        XCTAssertEqual(row.sourceId, "id.Withings")
        XCTAssertEqual(row.sourceName, "Withings")
        XCTAssertEqual(first.bodyFat?.value, 21.3)

        let later = now.addingTimeInterval(500)
        try sync([weight], now: later)
        try sync([bodyFat], kind: .bodyFat, now: later)
        XCTAssertEqual(try onlyWeighIn(), first)

        let newWeight = newID(weight), newBodyFat = newID(bodyFat)
        try sync([newWeight, newWeight], now: later)
        try sync([newBodyFat], kind: .bodyFat, now: later)
        var expected = first
        expected.weight?.healthUuid = newWeight.id.uuidString
        expected.bodyFat?.healthUuid = newBodyFat.id.uuidString
        XCTAssertEqual(try onlyWeighIn(), expected, "same rows, with the new IDs")
    }

    /// Health's value, time and source replace the stored ones. The day and
    /// UTC offset stay, even when Health now gives another time zone.
    func testAKnownReadingTakesWhatHealthHasNow() throws {
        try sync([HealthFixtures.reading(value: 82.4)])
        let first = try onlyWeighIn()

        var changed = HealthFixtures.reading(value: 82.1, offset: 0.4, timeZone: TimeZone(identifier: "Asia/Tokyo"))
        changed.sourceName = "Withings Health"
        XCTAssertNotEqual(changed.date, day)
        try sync([changed])
        var expected = first
        expected.weight?.value = 82.1
        expected.weight?.takenAt = changed.takenAt.timeIntervalSince1970
        expected.weight?.healthUuid = changed.id.uuidString
        expected.weight?.sourceName = "Withings Health"
        XCTAssertEqual(try onlyWeighIn(), expected)
    }

    func testAReadingIsRecognisedByItsSourceIDOrName() throws {
        let reading = HealthFixtures.reading()
        try sync([reading])
        var renamed = newID(reading)
        renamed.sourceName = "Withings Health"
        try sync([renamed])
        XCTAssertEqual(try onlyWeighIn().sourceName, "Withings Health")

        var moved = newID(renamed)
        moved.sourceID = "id.new"
        try sync([moved])
        XCTAssertEqual(try onlyWeighIn().sourceId, "id.new")

        // Another app, another time and the other kind are different readings.
        try sync([HealthFixtures.reading(source: "Garmin"), HealthFixtures.reading(offset: 1)])
        XCTAssertEqual(try db.weightReadings().count, 3)
    }

    func testAReadingNeverMatchesATypedOne() throws {
        try add(80)
        try sync([HealthFixtures.reading()])
        XCTAssertEqual(try db.weighIns().count, 2)
    }

    func testTheNearestReadingWinsThenTheLowestID() throws {
        // Rows 1 second apart, which one new reading is within reach of.
        try sync([HealthFixtures.reading(value: 80), HealthFixtures.reading(value: 81, offset: 1)])
        try sync([HealthFixtures.reading(value: 82, offset: 0.75)])
        XCTAssertEqual(try db.weightReadings().map(\.value), [80, 82])

        try sync([], deleted: try db.weightReadings().compactMap { $0.healthUuid.flatMap(UUID.init) })
        try sync([HealthFixtures.reading(value: 80), HealthFixtures.reading(value: 81, offset: 1)])
        try sync([HealthFixtures.reading(value: 82, offset: 0.5)])
        XCTAssertEqual(try db.weightReadings().map(\.value), [82, 81], "equally near: the lower ID")
    }

    func testAnAppReplacingAReadingKeepsItsRow() throws {
        let reading = HealthFixtures.reading(value: 82.4)
        try sync([reading])
        let id = try onlyWeighIn().id
        var corrected = newID(reading)
        corrected.value = 81
        try sync([corrected], deleted: [reading.id])
        XCTAssertEqual(try onlyWeighIn().id, id)
        XCTAssertEqual(try onlyWeighIn().weight?.value, 81)

        // A deleted one stays deleted, under its new ID, and can be restored.
        try db.deleteWeighIn(try onlyWeighIn())
        let again = newID(corrected)
        try sync([again], deleted: [corrected.id])
        XCTAssertEqual(try db.weighIns(), [])
        XCTAssertEqual(try db.deletedReadings().map(\.healthUuid), [again.id.uuidString])
        XCTAssertEqual(try db.deletedReadings().map(\.isGoneFromHealth), [false])
    }

    func testADeletedReadingStaysDeleted() throws {
        let reading = HealthFixtures.reading()
        try sync([reading])
        try db.deleteWeighIn(try onlyWeighIn())
        XCTAssertEqual(try db.deletedReadings(), [DeletedReading(
            healthUuid: reading.id.uuidString, kind: .weight, date: day, sourceId: "id.Withings",
            sourceName: "Withings", takenAt: start.timeIntervalSince1970, utcOffset: 0)])

        try sync([reading])
        var renamed = newID(reading)
        renamed.sourceName = "Withings Health"
        try sync([renamed])
        XCTAssertEqual(try db.weighIns(), [])
        XCTAssertEqual(try db.deletedReadings().map(\.healthUuid), [renamed.id.uuidString])
        XCTAssertEqual(try db.deletedReadings().map(\.sourceName), ["Withings Health"])
        try sync([reading, renamed])
        XCTAssertEqual(try db.weighIns(), [], "under its old and new ID")
        XCTAssertEqual(try db.deletedReadings().count, 1)
    }

    func testADeletionInHealthRemovesALiveReading() throws {
        let weight = HealthFixtures.reading(), bodyFat = HealthFixtures.reading(kind: .bodyFat, value: 20)
        try sync([weight])
        try sync([bodyFat], kind: .bodyFat)
        try sync([], kind: .bodyFat, deleted: [bodyFat.id, UUID()])
        XCTAssertNil(try onlyWeighIn().bodyFat)
        try sync([], deleted: [weight.id])
        XCTAssertEqual(try db.weighIns(), [])
        XCTAssertEqual(try db.deletedReadings(), [], "only a deletion in Trim is remembered")
    }

    func testAReadingDeletedInBothPlacesStillKeepsOutACopy() throws {
        let reading = HealthFixtures.reading()
        try sync([reading])
        try db.deleteWeighIn(try onlyWeighIn())
        try sync([], deleted: [reading.id])
        XCTAssertEqual(try db.deletedReadings().map(\.isGoneFromHealth), [true])

        let copy = newID(reading)
        try sync([copy])
        XCTAssertEqual(try db.weighIns(), [])
        XCTAssertEqual(try db.deletedReadings().map(\.healthUuid), [copy.id.uuidString])
        XCTAssertEqual(try db.deletedReadings().map(\.isGoneFromHealth), [false], "offered again")
    }

    func testALateReadingFollowsItsDeletedWeighIn() throws {
        for (first, late) in [(WeightKind.weight, WeightKind.bodyFat), (.bodyFat, .weight)] {
            for gone in [false, true] {
                db = try AppDatabase.inMemory()
                let reading = HealthFixtures.reading(kind: first, value: 30)
                try sync([reading], kind: first)
                try db.deleteWeighIn(try onlyWeighIn())
                if gone { try sync([], kind: first, deleted: [reading.id]) }

                let other = HealthFixtures.reading(kind: late, value: 30, offset: 0.5)
                try sync([other], kind: late)
                XCTAssertEqual(try db.weighIns(), [], "\(late), gone: \(gone)")
                let deleted = try XCTUnwrap(try db.deletedReadings().first { $0.kind == late })
                XCTAssertEqual(deleted.healthUuid, other.id.uuidString)
                XCTAssertFalse(deleted.isGoneFromHealth)

                // Another app's reading, and one a second later, are added.
                try sync(
                    [HealthFixtures.reading(kind: late, value: 30, source: "Garmin"),
                     HealthFixtures.reading(kind: late, value: 30, offset: 1.5)], kind: late)
                XCTAssertEqual(try db.weightReadings().count, 2)
            }
        }
    }

    func testAResultFromAnotherStateIsDropped() throws {
        XCTAssertNil(try db.weightSyncState(for: .weight))
        try db.setWeightHealth(true)
        XCTAssertNil(try db.weightSyncState(for: .weight), "Weight is off")
        try db.setWeightEnabled(true)
        let state = try XCTUnwrap(db.weightSyncState(for: .weight))
        XCTAssertEqual(state, WeightSyncState(kind: .weight, anchor: nil))

        let readings = [HealthFixtures.reading()]
        XCTAssertTrue(try db.applyWeightChanges(
            readings, kind: .weight, deleted: [], newAnchor: "phone:YQ==", expected: state, now: now))
        XCTAssertEqual(try db.weightSyncState(for: .weight)?.anchor, "phone:YQ==")
        XCTAssertEqual(try db.weightSyncState(for: .bodyFat)?.anchor, .some(nil), "each kind has its own")

        XCTAssertFalse(
            try db.applyWeightChanges(
                [HealthFixtures.reading(offset: 60)], kind: .weight, deleted: readings.map(\.id),
                newAnchor: "phone:Yg==", expected: state, now: now), "another sync finished first")
        let current = try XCTUnwrap(db.weightSyncState(for: .weight))
        try db.setWeightEnabled(false)
        XCTAssertFalse(
            try db.applyWeightChanges(
                [HealthFixtures.reading(offset: 60)], kind: .weight, deleted: [], newAnchor: "phone:Yg==",
                expected: current, now: now), "turned off meanwhile")
        XCTAssertEqual(try db.weightReadings().map(\.healthUuid), readings.map(\.id.uuidString))
        try db.setWeightEnabled(true)
        XCTAssertEqual(try db.weightSyncState(for: .weight), current)
    }

    /// Prints each import's time, so that running this on the iPhone measures
    /// the database part of a first import. A lookup without an index would
    /// take time with the square of the number of readings.
    func testTenThousandReadings() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "WeightTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        db = try AppDatabase.openPersonal(directory: folder)
        let readings = (0..<10_000).map { HealthFixtures.reading(offset: Double($0) * -3600) }
        for (name, batch) in [("first import", readings), ("again with new IDs", readings.map(newID))] {
            let time = try ContinuousClock().measure { try sync(batch) }
            print("10,000 readings, \(name): \(time)")
            XCTAssertLessThan(time, .seconds(10), name)
            XCTAssertEqual(try db.reader.read { try WeightReading.fetchCount($0) }, 10_000, name)
        }
        db = nil
    }

    // MARK: Deleting and restoring

    func testDeletingATypedWeighInForgetsIt() throws {
        try add(80, bodyFat: 20)
        try add(81, minutes: 1)
        try db.deleteWeighIn(try XCTUnwrap(db.weighIns().last))
        XCTAssertEqual(try db.weightReadings().map(\.value), [81])
        XCTAssertEqual(try db.deletedReadings(), [])
    }

    func testDeletingAWeighInReadBeforeItsBodyFatArrivedDeletesBoth() throws {
        for (first, late) in [(WeightKind.weight, WeightKind.bodyFat), (.bodyFat, .weight)] {
            db = try AppDatabase.inMemory()
            try sync([HealthFixtures.reading(kind: first, value: 30)], kind: first)
            let opened = try onlyWeighIn()
            try sync(
                [HealthFixtures.reading(kind: late, value: 30, offset: 0.5),
                 HealthFixtures.reading(kind: late, value: 30, source: "Garmin")], kind: late)
            try db.deleteWeighIn(opened)
            XCTAssertEqual(try db.weightReadings().map(\.sourceName), ["Garmin"])
            XCTAssertEqual(try db.deletedReadings().count, 2)
        }
    }

    /// The body fat within a second belongs to the newer weight's line.
    func testDeletingAWeighInLeavesAnotherLinesBodyFat() throws {
        try sync([HealthFixtures.reading(value: 80), HealthFixtures.reading(value: 81, offset: 1.6)])
        try sync([HealthFixtures.reading(kind: .bodyFat, value: 20, offset: 0.8)], kind: .bodyFat)
        let weighIns = try db.weighIns()
        XCTAssertEqual(weighIns.map { $0.weight?.value }, [81, 80])
        XCTAssertNotNil(weighIns.first?.bodyFat)
        try db.deleteWeighIn(try XCTUnwrap(weighIns.last))
        XCTAssertEqual(try onlyWeighIn(), weighIns.first)
    }

    func testRestoringKeepsTheDayAndOffsetAndWorksOnce() throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")
        var weight = HealthFixtures.reading(value: 82.4, timeZone: tokyo)
        var bodyFat = HealthFixtures.reading(kind: .bodyFat, value: 21.3, timeZone: tokyo)
        try sync([weight])
        try sync([bodyFat], kind: .bodyFat)
        XCTAssertEqual(try onlyWeighIn().date, day.adding(days: 1))
        try db.deleteWeighIn(try onlyWeighIn())
        XCTAssertEqual(try db.deletedReadings().count, 2)

        // Health now gives no time zone; the day would be another one.
        weight.timeZone = utc
        bodyFat.timeZone = utc
        let later = now.addingTimeInterval(500)
        try db.restoreReadings([weight], now: later)
        XCTAssertEqual(try db.deletedReadings().map(\.kind), [.bodyFat], "one that wasn't found stays")
        try db.restoreReadings([weight, bodyFat, HealthFixtures.reading(offset: 60)], now: later)
        XCTAssertEqual(try db.deletedReadings(), [])

        let restored = try onlyWeighIn()
        XCTAssertEqual(restored.weight?.value, 82.4)
        XCTAssertEqual(restored.bodyFat?.value, 21.3)
        for reading in [restored.weight, restored.bodyFat] {
            XCTAssertEqual(reading?.date, day.adding(days: 1))
            XCTAssertEqual(reading?.utcOffset, 9 * 3600)
            XCTAssertEqual(reading?.createdAt, later.timeIntervalSince1970)
        }
        try db.restoreReadings([weight, bodyFat], now: later)
        XCTAssertEqual(try onlyWeighIn(), restored)
    }

    // MARK: Settings

    func testOnlyTurningOffHealthClearsTheBookmarks() throws {
        func anchors() throws -> [String?] {
            try db.reader.read { db in
                try WeightKind.allCases.map {
                    try String.fetchOne(
                        db, sql: "SELECT value FROM setting WHERE key = ?", arguments: [$0.anchorKey.rawValue])
                }
            }
        }
        try turnOnHealth()
        for kind in WeightKind.allCases {
            try db.applyWeightChanges(
                [HealthFixtures.reading(kind: kind, value: 30)], kind: kind, deleted: [],
                newAnchor: "phone:\(kind.rawValue)", expected: XCTUnwrap(db.weightSyncState(for: kind)), now: now)
        }
        let stored = ["phone:weight", "phone:body_fat"]
        try db.setWeightEnabled(false)
        try db.setWeightEnabled(true)
        try db.setBodyFatEnabled(true)
        try db.setBodyFatEnabled(false)
        try db.setWeightStart(day)
        try db.setWeightStart(nil)
        try db.setWeightHealth(true)
        XCTAssertEqual(try anchors(), stored)

        try db.setWeightHealth(false)
        XCTAssertEqual(try anchors(), [nil, nil])
        XCTAssertEqual(try db.weightReadings().count, 2, "readings stay")
    }
}

extension AppDatabase {
    /// Every weigh-in, newest first.
    func weighIns() throws -> [WeighIn] {
        try reader.read { WeighIn.group(try WeightReading.fetchAll($0)) }
    }

    /// Every live reading, in the order it was added.
    func weightReadings() throws -> [WeightReading] {
        try reader.read { try WeightReading.order(Column("id")).fetchAll($0) }
    }

    /// Every row of `weight_deleted`, oldest reading first.
    func deletedReadings() throws -> [DeletedReading] {
        try reader.read { try DeletedReading.order(Column("taken_at"), Column("kind")).fetchAll($0) }
    }
}
