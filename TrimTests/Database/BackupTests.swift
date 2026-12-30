import GRDB
import XCTest
@testable import Trim

final class BackupTests: XCTestCase {
    private var folder: URL!
    private var database: AppDatabase!
    private var backup: BackupService!
    /// Export folders, which `BackupService` puts in the system temporary
    /// folder; removed after each test.
    private var exportFolders: [URL] = []
    private let day = LocalDate(year: 2026, month: 12, day: 7)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "BackupTests-\(UUID().uuidString)")
        let dataFolder = folder.appending(path: "data")
        database = try AppDatabase.openPersonal(directory: dataFolder)
        backup = BackupService(database: database, snapshotURL: dataFolder.appending(path: "pre-import.sqlite"))
    }

    override func tearDownWithError() throws {
        for exportFolder in exportFolders {
            try? FileManager.default.removeItem(at: exportFolder)
        }
        backup = nil
        database = nil
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Helpers

    private func addSampleData(kcal: Double = 52) throws {
        let food = try database.saveFood(FoodDraft(
            name: "Apple", brand: nil, source: .manual, barcode: "0000000000017", cnfID: nil, basis: .g,
            servingLabel: nil, per100OrServing: Nutrients(kcal: kcal, protein: 0.3, fat: 0.2, carbs: 14),
            portions: [PortionValue(label: "1 medium", amount: 182)]), id: nil)
        try database.logFood(foodID: food.id!, date: day, slot: .snacks, quantity: 1, unit: .portion(label: "1 medium", amount: 182))
        try database.quickAdd(kcal: 200, date: day, slot: .lunch)
        try database.addExercise(date: day, description: "Walk", kcal: 120)
        let meal = try database.createMeal(name: "Apple snack")
        try database.addMealItem(
            mealID: meal.id!, foodID: food.id!, quantity: 1, unit: .portion(label: "1 medium", amount: 182))
        try database.addMealItem(mealID: meal.id!, foodID: food.id!, quantity: 50, unit: .base)
        let everydayID = try database.everydayMealID(slot: .breakfast, today: day)
        try database.addMealItem(mealID: everydayID, foodID: food.id!, quantity: 100, unit: .base)
        try database.setFillsMissedDays(true, slot: .breakfast, today: day)
        try database.addDrink(date: day, type: .wine, subtype: "red", abv: 12.5, volume: 150, count: 1)
        try database.setAlcoholEnabled(true)
        try database.writer.write {
            try DaySteps(date: day, steps: 8000, everydaySteps: 7000, kcalPerStep: 0.02).upsert($0)
        }
    }

    private func allRows() throws -> [String: [Row]] {
        try database.reader.read { db in
            var result: [String: [Row]] = [:]
            for table in ["food", "portion", "log_entry", "exercise_entry", "setting", "meal", "meal_item", "everyday_day", "drink_entry", "meal_slot", "goal_change", "macro_goal_change", "day_steps", "health_deleted", "weight_reading", "weight_deleted"] {
                result[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY 1")
            }
            return result
        }
    }

    /// Exports, and records the folder for removal after the test.
    private func export() throws -> URL {
        let url = try backup.export()
        exportFolders.append(url.deletingLastPathComponent())
        return url
    }

    private func allFoods() throws -> [Food] {
        try database.reader.read { try Food.order(Column("id")).fetchAll($0) }
    }

    private func dayData(_ date: LocalDate) throws -> DayData {
        try database.reader.read { try DayRequest(date: date).fetch($0) }
    }

    private func entryCount() throws -> Int {
        try database.reader.read { try LogEntry.fetchCount($0) }
    }

    private static func pageSize(of url: URL) throws -> Int {
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false))
        defer { try? queue.close() }
        return try queue.read { try Int.fetchOne($0, sql: "PRAGMA page_size")! }
    }

    /// Writes a file inside the test folder and returns its URL.
    private func file(named name: String, _ write: (URL) throws -> Void) rethrows -> URL {
        let url = folder.appending(path: name)
        try write(url)
        return url
    }

    /// An export whose database is changed by `edit` after it was written.
    private func editedExport(_ edit: (Database) throws -> Void) throws -> URL {
        let url = try export()
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false))
        try queue.writeWithoutTransaction { try edit($0) }
        try queue.close()
        return url
    }

    private func assertImportFails(
        _ url: URL, with expected: String, file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await backup.inspect(pickedURL: url)
            XCTFail("Import of \(url.lastPathComponent) succeeded", file: file, line: line)
        } catch let error as ImportError {
            XCTAssertEqual("\(error)".prefix(expected.count), Substring(expected), "\(error)", file: file, line: line)
        } catch {
            XCTFail("Unexpected error \(error)", file: file, line: line)
        }
    }

    // MARK: Round trip, settings, undo

    /// Turns Apple Health on and adds two workouts, one then deleted in Trim.
    @discardableResult
    private func addWorkouts() throws -> [HealthWorkout] {
        let workouts = [HealthFixtures.workout(), HealthFixtures.workout(offset: 120)]
        try database.setHealthSync(since: HealthFixtures.start.addingTimeInterval(-86_400))
        try database.applyWorkouts(
            workouts, deleted: [], newAnchor: "phone:YQ==", expected: XCTUnwrap(database.healthSyncState()))
        try database.deleteExercise(id: XCTUnwrap(database.healthEntries().last?.id))
        return workouts
    }

    /// Turns on weight and its Apple Health switch, and adds two typed
    /// weigh-ins, one with body fat, and two from Health, one then deleted in
    /// Trim. Returns the readings from Health.
    @discardableResult
    private func addWeights() throws -> [HealthReading] {
        try database.setWeightEnabled(true)
        try database.setBodyFatEnabled(true)
        try database.setWeightHealth(true)
        try database.setWeightStart(day)
        try database.addWeighIn(weight: 82.4, bodyFat: 21.3, takenAt: HealthFixtures.start, now: HealthFixtures.start)
        try database.addWeighIn(
            weight: 82.1, bodyFat: nil, takenAt: HealthFixtures.start.addingTimeInterval(-60), now: HealthFixtures.start)
        let readings = [HealthFixtures.reading(offset: 7200), HealthFixtures.reading(offset: 3600)]
        try database.applyWeightChanges(
            readings, kind: .weight, deleted: [], newAnchor: "phone:YQ==",
            expected: XCTUnwrap(database.weightSyncState(for: .weight)))
        try database.deleteWeighIn(XCTUnwrap(database.weighIns().first { $0.takenAt == readings[1].takenAt.timeIntervalSince1970 }))
        return readings
    }

    func testExportThenImportGivesSameRows() async throws {
        try addSampleData()
        try addWorkouts()
        try addWeights()
        // Goals on two dates: the export keeps the goal history.
        try database.setGoal(2100, today: day.adding(days: -3))
        try database.setGoal(1900, today: day)
        try database.setMacroGoals(.starting, today: day.adding(days: -2))
        try database.setMacroGoals(MacroGoals(protein: 30, fat: 30, carbs: 40), today: day)
        try database.setNutrientTargetsEnabled(true)
        let before = try allRows()
        XCTAssertEqual(before["goal_change"]?.count, 2)
        XCTAssertEqual(before["macro_goal_change"]?.count, 2)
        XCTAssertEqual(before["weight_reading"]?.count, 4)
        XCTAssertEqual(before["weight_deleted"]?.count, 1)
        let exported = try export()
        XCTAssertTrue(exported.lastPathComponent.hasPrefix("Trim-"))
        XCTAssertEqual(exported.pathExtension, "sqlite")

        // Change the live data, then import the export over it.
        try database.quickAdd(kcal: 999, date: day, slot: .dinner)
        try database.setGoal(2500, today: day.adding(days: 1))
        try database.deleteWeighIn(XCTUnwrap(database.weighIns().first))
        try database.setWeightStart(nil)

        let candidate = try await backup.inspect(pickedURL: exported)
        XCTAssertEqual(candidate.backup.foodCount, 1)
        // Food, quick add, exercise, the synced workout, the drink and the two
        // typed weigh-ins; then the extra quick add.
        XCTAssertEqual(candidate.backup.entryCount, 7)
        XCTAssertEqual(candidate.current.entryCount, 8)
        try backup.commit(candidate)

        XCTAssertEqual(try allRows(), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: candidate.tempURL.path(percentEncoded: false)))
    }

    func testSettingsComeFromBackupAndUndoRestoresThem() async throws {
        try database.setGoal(1800)
        try database.setExerciseMode(.trackedOnly)
        let exported = try export()

        try database.setGoal(2200)
        try database.setExerciseMode(.addsToBudget)

        try backup.commit(try await backup.inspect(pickedURL: exported))
        XCTAssertEqual(try database.settings(), AppSettings(goalKcal: 1800, exerciseMode: .trackedOnly))

        try backup.undoLastImport()
        XCTAssertEqual(try database.settings(), AppSettings(goalKcal: 2200, exerciseMode: .addsToBudget))
    }

    func testMealSlotsComeFromBackupAndUndoRestoresThem() async throws {
        let brunch = try database.addSlot(name: "Brunch")
        try database.quickAdd(kcal: 100, date: day, slot: brunch.slot)
        try database.renameSlot(.snacks, name: "Evening")
        try database.quickAdd(kcal: 100, date: day, slot: .lunch)
        try database.removeSlot(.lunch)
        let backedUp = try database.mealSlots()
        let exported = try export()

        try database.renameSlot(brunch.slot, name: "Late breakfast")
        try database.restoreSlot(.lunch)
        try database.addSlot(name: "Supper")
        let changed = try database.mealSlots()
        XCTAssertNotEqual(changed, backedUp)

        try backup.commit(try await backup.inspect(pickedURL: exported))
        XCTAssertEqual(try database.mealSlots(), backedUp)

        try backup.undoLastImport()
        XCTAssertEqual(try database.mealSlots(), changed)
    }

    /// A backup made with exercise off brings back both the setting and the
    /// hidden entry; undo puts back what was there before.
    func testExerciseOffAndItsEntriesComeFromBackup() async throws {
        let walk = try database.addExercise(date: day, description: "Walk", kcal: 120)
        try database.setExerciseMode(.off)
        let exported = try export()

        try database.setExerciseMode(.addsToBudget)
        try database.deleteExercise(id: walk.id!)

        try backup.commit(try await backup.inspect(pickedURL: exported))
        XCTAssertEqual(try database.settings().exerciseMode, .off)
        let imported = try await database.reader.read { try ExerciseEntry.fetchCount($0) }
        XCTAssertEqual(imported, 1)

        try backup.undoLastImport()
        XCTAssertEqual(try database.settings().exerciseMode, .addsToBudget)
        let restored = try await database.reader.read { try ExerciseEntry.fetchCount($0) }
        XCTAssertEqual(restored, 0)
    }

    /// The week start comes back from a backup; undo puts back the one
    /// that was there before.
    func testWeekStartComesFromBackup() async throws {
        try database.setWeekStart(.monday)
        let exported = try export()
        try database.setWeekStart(.saturday)

        try backup.commit(try await backup.inspect(pickedURL: exported))
        XCTAssertEqual(try database.settings().weekStart, .monday)

        try backup.undoLastImport()
        XCTAssertEqual(try database.settings().weekStart, .saturday)
    }

    func testUndoRestoresDataAndDeletesSnapshot() async throws {
        let exported = try export()  // empty data
        try addSampleData()
        try addWeights()
        let before = try allRows()
        XCTAssertFalse(backup.hasUndoSnapshot)

        try backup.commit(try await backup.inspect(pickedURL: exported))
        XCTAssertTrue(backup.hasUndoSnapshot)
        XCTAssertEqual(try entryCount(), 0)
        XCTAssertEqual(try database.weightReadings(), [])

        try backup.undoLastImport()
        XCTAssertFalse(backup.hasUndoSnapshot)
        XCTAssertEqual(try allRows(), before)
        XCTAssertThrowsError(try backup.undoLastImport())
    }

    // MARK: Goal weight

    func testGoalWeightSettingsAreExportedAndReset() async throws {
        try database.setGoalWeight(75)
        try database.setWeightPace(.quarter)
        try database.setSex(.male)
        try database.setBirthYear(1986)
        try database.setHeight(180)
        try database.setActivityLevel(.light)
        try database.setSuggestWithBodyFat(true)
        try database.setMacroGoals(.starting)
        try database.setNutrientTargetsEnabled(true)
        let before = try database.settings()
        let exported = try export()
        try backup.factoryReset()
        XCTAssertEqual(try database.settings(), .defaults)
        try backup.commit(try await backup.inspect(pickedURL: exported))
        XCTAssertEqual(try database.settings(), before)
    }

    // MARK: Apple Health

    /// Importing an older backup, then reading every workout again, adds
    /// none twice and none that was deleted.
    func testSyncingAgainAfterAnImportAddsNothingTwice() async throws {
        let workouts = try addWorkouts()
        let exported = try export()
        try backup.factoryReset()
        XCTAssertNil(try database.healthSyncState())
        try backup.commit(try await backup.inspect(pickedURL: exported))
        let state = try XCTUnwrap(database.healthSyncState())
        XCTAssertEqual(state.anchor, "phone:YQ==")
        try database.applyWorkouts(workouts, deleted: [], newAnchor: nil, expected: state)
        XCTAssertEqual(try database.healthEntries().map(\.healthUuid), [workouts[0].id.uuidString])
    }

    /// A sync that started before an import and finished after it writes
    /// nothing.
    func testASyncFromBeforeAnImportIsDropped() async throws {
        try addWorkouts()
        let exported = try export()
        let late = HealthFixtures.workout(offset: 240)
        try database.applyWorkouts(
            [], deleted: [], newAnchor: "phone:Yg==", expected: XCTUnwrap(database.healthSyncState()))
        let beforeImport = try XCTUnwrap(database.healthSyncState())
        try backup.commit(try await backup.inspect(pickedURL: exported))
        let imported = try allRows()
        XCTAssertFalse(
            try database.applyWorkouts([late], deleted: [], newAnchor: "phone:Yw==", expected: beforeImport))
        XCTAssertEqual(try allRows(), imported)
    }

    func testASyncFromBeforeAFactoryResetIsDropped() throws {
        try addWorkouts()
        let late = HealthFixtures.workout(offset: 240)
        let beforeReset = try XCTUnwrap(database.healthSyncState())
        try backup.factoryReset()
        let reset = try allRows()
        XCTAssertFalse(
            try database.applyWorkouts([late], deleted: [], newAnchor: "phone:Yw==", expected: beforeReset))
        XCTAssertEqual(try allRows(), reset)
    }

    /// On a new phone, a workout synced before the import must not make the
    /// backup look older.
    func testASyncedWorkoutDoesNotMakeABackupLookOlder() async throws {
        try addSampleData()
        let exported = try export()
        try backup.factoryReset()
        try addWorkouts()
        try await database.writer.write { try $0.execute(sql: "UPDATE exercise_entry SET created_at = 9e9") }

        let candidate = try await backup.inspect(pickedURL: exported)
        XCTAssertFalse(candidate.isOlder)
        XCTAssertNil(candidate.current.lastAddedAt)
        XCTAssertEqual(candidate.current.entryCount, 1)
        backup.discard(candidate)
    }

    /// As on a new phone (CUJ 7): the whole history is read again, with new
    /// IDs and the app renamed.
    func testReadingWeightAgainAfterAnImportAddsNothingTwice() async throws {
        let readings = try addWeights()
        let exported = try export()
        try backup.factoryReset()
        XCTAssertNil(try database.weightSyncState(for: .weight))
        try backup.commit(try await backup.inspect(pickedURL: exported))
        let state = try XCTUnwrap(database.weightSyncState(for: .weight))
        XCTAssertEqual(state.anchor, "phone:YQ==")
        let again = readings.map {
            var reading = $0
            reading.id = UUID()
            reading.sourceName = "Withings Health"
            return reading
        }
        let count = try database.weightReadings().count
        for batch in [readings, again] {
            try database.applyWeightChanges(batch, kind: .weight, deleted: [], newAnchor: nil, expected: state)
            XCTAssertEqual(try database.weightReadings().count, count)
            XCTAssertEqual(
                try database.weightReadings().compactMap(\.healthUuid), [batch[0].id.uuidString])
            XCTAssertEqual(try database.deletedReadings().map(\.healthUuid), [batch[1].id.uuidString])
        }
    }

    func testAWeightSyncFromBeforeAnImportIsDropped() async throws {
        try addWeights()
        let exported = try export()
        try database.applyWeightChanges(
            [], kind: .weight, deleted: [], newAnchor: "phone:Yg==",
            expected: XCTUnwrap(database.weightSyncState(for: .weight)))
        let beforeImport = try XCTUnwrap(database.weightSyncState(for: .weight))
        try backup.commit(try await backup.inspect(pickedURL: exported))
        let imported = try allRows()
        XCTAssertFalse(try database.applyWeightChanges(
            [HealthFixtures.reading(offset: 9000)], kind: .weight, deleted: [], newAnchor: "phone:Yw==",
            expected: beforeImport))
        XCTAssertEqual(try allRows(), imported)
    }

    func testAWeightSyncFromBeforeAFactoryResetIsDropped() throws {
        try addWeights()
        let beforeReset = try XCTUnwrap(database.weightSyncState(for: .weight))
        try backup.factoryReset()
        let reset = try allRows()
        XCTAssertFalse(try database.applyWeightChanges(
            [HealthFixtures.reading(offset: 9000)], kind: .weight, deleted: [], newAnchor: "phone:Yw==",
            expected: beforeReset))
        XCTAssertEqual(try allRows(), reset)
    }

    /// WG10: the last food entry is Dec 1, a backup is from Dec 2, and typed
    /// weights run to Dec 20.
    func testTypedWeightsMakeABackupOlder() async throws {
        let utc = Calendar.gregorian(timeZone: HealthFixtures.utc)
        func noon(_ day: Int) throws -> Date {
            try XCTUnwrap(LocalDate(year: 2026, month: 12, day: day).noon(in: utc))
        }
        try database.quickAdd(kcal: 200, date: LocalDate(year: 2026, month: 12, day: 1), slot: .lunch)
        let foodTime = try noon(1).timeIntervalSince1970
        try await database.writer.write {
            try $0.execute(sql: "UPDATE log_entry SET created_at = ?", arguments: [foodTime])
        }
        let exported = try export()
        for day in [10, 20] {
            try database.addWeighIn(weight: 82, bodyFat: 21, takenAt: noon(day), now: noon(day))
        }

        let candidate = try await backup.inspect(pickedURL: exported)
        XCTAssertTrue(candidate.isOlder)
        XCTAssertEqual(candidate.backup.lastAddedAt, try noon(1))
        XCTAssertEqual(candidate.current.lastAddedAt, try noon(20))
        XCTAssertEqual(candidate.backup.entryCount, 1)
        XCTAssertEqual(candidate.current.entryCount, 3, "one per weigh-in")
        backup.discard(candidate)
    }

    /// Like a synced workout, but left out of the count as well.
    func testAReadingFromHealthDoesNotCountInTheSummary() throws {
        try database.setWeightEnabled(true)
        try database.setWeightHealth(true)
        try database.applyWeightChanges(
            [HealthFixtures.reading()], kind: .weight, deleted: [], newAnchor: nil,
            expected: XCTUnwrap(database.weightSyncState(for: .weight)))
        XCTAssertEqual(
            try database.reader.read(BackupService.summary), DataSummary(lastAddedAt: nil, foodCount: 0, entryCount: 0))
    }

    // MARK: Factory reset

    func testFactoryResetLeavesAFirstLaunchDatabase() throws {
        try addSampleData()
        try addWorkouts()
        try addWeights()
        try database.setGoal(1800)
        try database.setExerciseMode(.off)
        try database.setWeekStart(.monday)
        try database.setNutrientsEnabled(true)
        try database.renameSlot(.snacks, name: "Evening")
        try database.addSlot(name: "Brunch")

        try backup.factoryReset()

        XCTAssertEqual(try database.settings(), AppSettings(goalKcal: nil, exerciseMode: .addsToBudget))
        XCTAssertEqual(try database.mealSlots(), .defaults)
        let reset = try allRows()
        database = try AppDatabase.inMemory()
        XCTAssertEqual(reset, try allRows())
    }

    func testFactoryResetDeletesTheUndoSnapshot() async throws {
        try backup.commit(try await backup.inspect(pickedURL: try export()))
        XCTAssertTrue(backup.hasUndoSnapshot)
        try backup.factoryReset()
        XCTAssertFalse(backup.hasUndoSnapshot)
        XCTAssertThrowsError(try backup.undoLastImport())
    }

    func testDataLoggedAfterAFactoryResetSurvivesReopening() throws {
        try addSampleData()
        try backup.factoryReset()
        try database.quickAdd(kcal: 321, date: day, slot: .lunch)

        database = nil
        backup = nil
        database = try AppDatabase.openPersonal(directory: folder.appending(path: "data"))
        XCTAssertEqual(try database.reader.read { try LogEntry.fetchAll($0) }.map(\.kcal), [321])
        XCTAssertEqual(try allFoods(), [])
    }

    /// The live database is in WAL mode, so without a checkpoint the old
    /// rows would stay in `personal.sqlite`.
    func testFactoryResetLeavesNoOldRowsOnDisk() throws {
        let name = "Distinctive rutabaga"
        _ = try database.saveFood(FoodDraft(
            name: name, brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .g, servingLabel: nil,
            per100OrServing: Nutrients(kcal: 38, protein: 1, fat: 0, carbs: 9), portions: []), id: nil)
        // Into the main file, where the copy alone wouldn't remove it.
        try database.writer.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
        XCTAssertEqual(try liveFiles(containing: name), ["personal.sqlite"])

        try backup.factoryReset()
        XCTAssertEqual(try liveFiles(containing: name), [])
    }

    func testFactoryResetKeepsTheDataWhenTheSnapshotCantBeDeleted() throws {
        try addSampleData()
        let before = try allRows()
        let locked = folder.appending(path: "locked")
        let path = locked.path(percentEncoded: false)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        let snapshotURL = locked.appending(path: "pre-import.sqlite")
        try Data("snapshot".utf8).write(to: snapshotURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }

        XCTAssertThrowsError(try BackupService(database: database, snapshotURL: snapshotURL).factoryReset())
        XCTAssertEqual(try allRows(), before)
    }

    func testFactoryResetKeepsTheDataWhenTheCopyFails() throws {
        try addSampleData()
        let before = try allRows()
        let other = try DatabaseQueue(path: folder.appending(path: "data/personal.sqlite").path(percentEncoded: false))
        // Holds the write lock while the reset runs.
        try other.inTransaction(.immediate) { _ in
            XCTAssertThrowsError(try backup.factoryReset())
            return .rollback
        }
        try other.close()
        XCTAssertEqual(try allRows(), before)
    }

    /// Another connection reading the old data blocks the checkpoint. The
    /// data is gone from the app by then, so the reset still succeeds.
    func testFactoryResetSucceedsWhenTheCheckpointFails() throws {
        try addSampleData()
        let other = try DatabaseQueue(path: folder.appending(path: "data/personal.sqlite").path(percentEncoded: false))
        try other.read { db in
            XCTAssertGreaterThan(try LogEntry.fetchCount(db), 0)
            XCTAssertNoThrow(try backup.factoryReset())
            // The checkpoint didn't finish: the new data is still in the WAL file.
            let wal = folder.appending(path: "data/personal.sqlite-wal")
            XCTAssertGreaterThan(try Data(contentsOf: wal).count, 0)
        }
        try other.close()
        XCTAssertEqual(try entryCount(), 0)
        XCTAssertEqual(try allFoods(), [])
    }

    /// The app's export folders are inside the temporary folder that a
    /// factory reset empties.
    func testExportFoldersAreInTheTemporaryFolder() throws {
        let live = BackupService(
            database: database, snapshotURL: URL.personalDataFolder.appending(path: "pre-import.sqlite"))
        let url = try live.export()
        exportFolders.append(url.deletingLastPathComponent())
        let temporary = URL.temporaryDirectory.resolvingSymlinksInPath().path(percentEncoded: false)
        XCTAssertTrue(
            url.resolvingSymlinksInPath().path(percentEncoded: false).hasPrefix(temporary), "\(url) isn't in \(temporary)")
    }

    func testRemoveTemporaryFilesEmptiesTheFolder() throws {
        let temporary = folder.appending(path: "tmp")
        let inner = temporary.appending(path: "export")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try Data("copy".utf8).write(to: inner.appending(path: "Trim.sqlite"))
        BackupService.removeTemporaryFiles(in: temporary)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: temporary.path(percentEncoded: false)), [])
    }

    /// The live database's files whose bytes contain `text`.
    private func liveFiles(containing text: String) throws -> [String] {
        try ["personal.sqlite", "personal.sqlite-wal"].filter { name in
            let url = folder.appending(path: "data").appending(path: name)
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return false }
            return try Data(contentsOf: url).range(of: Data(text.utf8)) != nil
        }
    }

    /// The app fills in nutrients after an import and after an undo.
    func testAfterImportRunsOnceForCommitAndOnceForUndo() async throws {
        let calls = Counter()
        let counted = BackupService(
            database: database, snapshotURL: backup.snapshotURL, afterImport: { calls.increment() })
        let exported = try export()
        try counted.commit(try await counted.inspect(pickedURL: exported))
        XCTAssertEqual(calls.value, 1)
        try counted.undoLastImport()
        XCTAssertEqual(calls.value, 2)
    }

    func testIsOlderWhenBackupsNewestEntryIsEarlier() async throws {
        try addSampleData()
        let exported = try export()
        try database.quickAdd(kcal: 10, date: day.adding(days: -30), slot: .snacks)

        let candidate = try await backup.inspect(pickedURL: exported)
        XCTAssertTrue(candidate.isOlder)
        backup.discard(candidate)

        let newer = try await backup.inspect(pickedURL: try export())
        XCTAssertFalse(newer.isOlder)
        backup.discard(newer)
    }

    func testSummaryCountsDrinks() throws {
        let inMemory = try AppDatabase.inMemory()
        try inMemory.quickAdd(kcal: 200, date: day, slot: .lunch)
        let drink = try inMemory.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        try inMemory.writer.write {
            try $0.execute(sql: "UPDATE log_entry SET created_at = 100")
            try $0.execute(sql: "UPDATE drink_entry SET created_at = 500 WHERE id = ?", arguments: [drink.id!])
        }
        let summary = try inMemory.reader.read(BackupService.summary)
        XCTAssertEqual(summary.entryCount, 2)
        XCTAssertEqual(summary.lastAddedAt, Date(timeIntervalSince1970: 500))
    }

    func testIsOlderRule() {
        let earlier = DataSummary(lastAddedAt: Date(timeIntervalSince1970: 100), foodCount: 0, entryCount: 1)
        let later = DataSummary(lastAddedAt: Date(timeIntervalSince1970: 200), foodCount: 0, entryCount: 1)
        let empty = DataSummary(lastAddedAt: nil, foodCount: 0, entryCount: 0)
        XCTAssertTrue(BackupService.isOlder(backup: earlier, current: later))
        XCTAssertFalse(BackupService.isOlder(backup: later, current: earlier))
        XCTAssertTrue(BackupService.isOlder(backup: empty, current: later))
        XCTAssertFalse(BackupService.isOlder(backup: later, current: empty))
        XCTAssertFalse(BackupService.isOlder(backup: empty, current: empty))
    }

    func testDiscardRemovesTemporaryCopy() async throws {
        let candidate = try await backup.inspect(pickedURL: try export())
        XCTAssertTrue(FileManager.default.fileExists(atPath: candidate.tempURL.path(percentEncoded: false)))
        backup.discard(candidate)
        XCTAssertFalse(FileManager.default.fileExists(atPath: candidate.tempURL.path(percentEncoded: false)))
        XCTAssertFalse(backup.hasUndoSnapshot)
    }

    // MARK: Rejections

    func testTextFileIsNotADatabase() async throws {
        let url = try file(named: "notes.sqlite") {
            try Data(String(repeating: "Not a database. ", count: 200).utf8).write(to: $0)
        }
        await assertImportFails(url, with: "notADatabase")
    }

    func testOtherAppsDatabaseIsRejected() async throws {
        let url = try file(named: "other.sqlite") { url in
            let queue = try DatabaseQueue(path: url.path(percentEncoded: false))
            try queue.write { try $0.execute(sql: "CREATE TABLE note (id INTEGER PRIMARY KEY, text TEXT)") }
            try queue.close()
        }
        await assertImportFails(url, with: "notThisApp")
    }

    func testDamagedFileIsRejected() async throws {
        try addSampleData()
        let url = try export()
        let pageSize = try Self.pageSize(of: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seek(toOffset: UInt64(pageSize))
        try handle.write(contentsOf: Data(count: 8))
        try handle.close()

        await assertImportFails(url, with: "damaged")
    }

    func testAddedTriggerIsUnexpectedSchema() async throws {
        let url = try editedExport { db in
            try db.execute(sql: "CREATE TRIGGER food_touch AFTER UPDATE ON food BEGIN SELECT 1; END")
        }
        await assertImportFails(url, with: "unexpectedSchema")
    }

    func testExtraColumnIsUnexpectedSchema() async throws {
        let url = try editedExport { db in
            try db.execute(sql: "ALTER TABLE food ADD COLUMN unexpected_extra REAL")
        }
        await assertImportFails(url, with: "unexpectedSchema")
    }

    func testEntryInAMissingSlotIsDamaged() async throws {
        let url = try editedExport { db in
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            try db.execute(sql: """
                INSERT INTO log_entry (date, slot, created_at, kind, name, basis, kcal, quantity, unit)
                VALUES ('2026-12-07', 'nope', 0, 'quick', 'Quick add', 'serving', 100, 1, 'serving')
                """)
        }
        await assertImportFails(url, with: "damaged")
    }

    func testDrinkInAMissingSlotIsDamaged() async throws {
        let url = try editedExport { db in
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            try db.execute(sql: """
                INSERT INTO drink_entry (date, created_at, type, subtype, abv, volume_ml, count, kcal, carbs, slot)
                VALUES ('2026-12-07', 0, 'beer', 'regular', 5, 341, 1, 140, 12, 'nope')
                """)
        }
        await assertImportFails(url, with: "damaged")
    }

    func testNewerVersionIsRejected() async throws {
        let url = try editedExport { db in
            try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v999')")
        }
        await assertImportFails(url, with: "newerVersion")
    }

    func testLiveDataUnchangedAfterRejection() async throws {
        try addSampleData()
        let before = try allRows()
        let url = try file(named: "junk.sqlite") { try Data("junk".utf8).write(to: $0) }
        _ = try? await backup.inspect(pickedURL: url)
        XCTAssertEqual(try allRows(), before)
        XCTAssertFalse(backup.hasUndoSnapshot)
    }

    func testReopeningKeepsData() throws {
        try addSampleData()
        let before = try allRows()
        database = nil
        backup = nil
        database = try AppDatabase.openPersonal(directory: folder.appending(path: "data"))
        XCTAssertEqual(try allRows(), before)
    }

    func testSummaryLeavesRecipesOutOfTheFoodCount() throws {
        try addSampleData()
        let before = try database.reader.read(BackupService.summary)
        try database.createRecipe(name: "Chili")
        let after = try database.reader.read(BackupService.summary)
        XCTAssertEqual(after, before)
        XCTAssertEqual(after.foodCount, 1)
    }

    // MARK: Migration fixtures

    /// Every saved export in `Fixtures/exports/`, one per schema version.
    /// They are never regenerated.
    private static func fixtureURLs() throws -> [URL] {
        let bundle = Bundle(for: BackupTests.self)
        let urls = (bundle.urls(forResourcesWithExtension: "sqlite", subdirectory: "Fixtures/exports") ?? [])
            + (bundle.urls(forResourcesWithExtension: "sqlite", subdirectory: nil) ?? [])
        let fixtures = urls.filter { $0.lastPathComponent.range(of: #"^v\d+\.sqlite$"#, options: .regularExpression) != nil }
        return fixtures.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Imports a copy, so the fixture in the bundle is never written to.
    private func importFixture(_ url: URL) async throws {
        let copy = try file(named: url.lastPathComponent) { try FileManager.default.copyItem(at: url, to: $0) }
        let candidate = try await backup.inspect(pickedURL: copy)
        XCTAssertGreaterThan(candidate.backup.entryCount, 0, url.lastPathComponent)
        try backup.commit(candidate)
    }

    /// The v5 migration rebuilds `log_entry`. Every row of every fixture
    /// comes through it with every column unchanged.
    func testEveryFixtureKeepsEveryEntryColumn() async throws {
        for url in try Self.fixtureURLs() {
            var configuration = Configuration()
            configuration.readonly = true
            let raw = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
            let before = try await raw.read { try Row.fetchAll($0, sql: "SELECT * FROM log_entry ORDER BY id") }
            let columns = try await raw.read { try $0.columns(in: "log_entry").map(\.name) }
            let hasSlots = try await raw.read { try $0.tableExists("meal_slot") }
            try raw.close()
            XCTAssertFalse(before.isEmpty, url.lastPathComponent)

            try await importFixture(url)
            // Later migrations add columns; the fixture's own are unchanged.
            let after = try await database.reader.read {
                try Row.fetchAll($0, sql: "SELECT \(columns.joined(separator: ", ")) FROM log_entry ORDER BY id")
            }
            XCTAssertEqual(after, before, url.lastPathComponent)
            // v8's nutrients start unknown: this test's service fills nothing in.
            if !columns.contains("sodium") {
                let filled = try await database.reader.read {
                    try Int.fetchOne($0, sql: "SELECT count(*) FROM log_entry WHERE sodium IS NOT NULL OR fibre IS NOT NULL")
                }
                XCTAssertEqual(filled, 0, url.lastPathComponent)
            }
            // Fixtures made before v5 get the four default slots.
            if !hasSlots {
                XCTAssertEqual(try database.mealSlots(), .defaults, url.lastPathComponent)
            }
        }
    }

    func testEveryFixtureImports() async throws {
        let fixtures = try Self.fixtureURLs()
        XCTAssertTrue(fixtures.contains { $0.lastPathComponent == "v1.sqlite" }, "v1.sqlite is missing from the test bundle")
        for url in fixtures {
            try await importFixture(url)
        }
    }

    /// The v1 export from M1: one food of each basis, foods with portions, a
    /// quick add, an exercise entry, a goal and a non-default exercise mode.
    func testV1FixtureKeepsItsData() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v1.sqlite" })
        try await importFixture(url)

        XCTAssertEqual(try database.settings(), AppSettings(goalKcal: 1650, exerciseMode: .trackedOnly))
        let foods = try allFoods()
        XCTAssertEqual(foods.map(\.basis), [.serving, .ml, .g])
        XCTAssertEqual(try database.portions(foodID: foods[2].id!).map(\.value), [PortionValue(label: "1 cup", amount: 80)])

        let day = try dayData(LocalDate(year: 2026, month: 12, day: 8))
        XCTAssertEqual(day.entries(in: .snacks).map(\.kind), [.quick])
        XCTAssertEqual(day.entries(in: .dinner).first?.amountUnit, .portion(label: "1 cup", amount: 80))
        XCTAssertEqual(day.totals.foodKcal, 170 + 100 + 100 + 144 + 200, accuracy: 1e-6)
        XCTAssertEqual(day.totals.exerciseKcal, 300)
    }

    /// The v4 export from the Simulator, saved 2026-12-10: the recipe "Pb
    /// sammich", with two ingredients and 1 serving, logged as 2 servings,
    /// and the meal "Cappa".
    func testV4FixtureKeepsItsRecipe() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v4.sqlite" })
        try await importFixture(url)

        let recipes = try await database.reader.read { try MealsListRequest(query: "", recipes: true).fetch($0) }
        XCTAssertEqual(recipes.map(\.meal.name), ["Pb sammich"])
        let recipe = try XCTUnwrap(recipes.first)
        XCTAssertEqual(recipe.meal.servings, 1)
        XCTAssertEqual(recipe.items.map(\.food.name), ["100% Whole Wheat Sandwich Bread", "Smooth Peanut Butter"])
        XCTAssertEqual(recipe.items.map(\.item.amountUnit), [
            .portion(label: "2 slices (79 g)", amount: 79), .portion(label: "1 tbsp (15 g)", amount: 15),
        ])
        XCTAssertTrue(recipe.canLog)
        // Bread 79 g at 266.67/100 g and peanut butter 15 g at 600/100 g.
        let food = try XCTUnwrap(recipe.recipeFood)
        XCTAssertEqual(food.kcal, 800 / 3 * 0.79 + 90, accuracy: 1e-6)
        XCTAssertEqual(food.kcal, recipe.totalKcal, accuracy: 1e-6)

        let day = try dayData(LocalDate(year: 2026, month: 12, day: 10))
        let logged = try XCTUnwrap(day.entries(in: .breakfast).first)
        XCTAssertEqual(day.entries(in: .breakfast).count, 1)
        XCTAssertEqual(logged.foodId, food.id)
        XCTAssertEqual(logged.quantity, 2)
        XCTAssertEqual(logged.totals.kcal, 2 * food.kcal, accuracy: 1e-6)

        let meals = try await database.reader.read { try MealsListRequest(query: "").fetch($0) }
        XCTAssertEqual(meals.map(\.meal.name), ["Cappa"])
        XCTAssertNil(meals.first?.meal.servings)
    }

    /// The v3 export from the Simulator, saved 2026-12-09: alcohol on, a
    /// 473 mL light beer at 4.3% and a 30 mL straight spirit at 45%, two
    /// food entries and the meal "Cappa".
    func testV3FixtureKeepsItsDrinks() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v3.sqlite" })
        try await importFixture(url)

        XCTAssertTrue(try database.settings().alcoholEnabled)
        let day = try dayData(LocalDate(year: 2026, month: 12, day: 9))
        XCTAssertEqual(day.drinks.map(\.type), [.beer, .spirit])
        XCTAssertEqual(day.drinks.map(\.subtype), ["light", "straight"])
        XCTAssertEqual(day.drinks.map(\.count), [1, 1])
        XCTAssertEqual(day.drinks[0].kcal, 142.604297, accuracy: 1e-6)
        XCTAssertEqual(day.drinks[0].carbs, 7.568, accuracy: 1e-9)
        XCTAssertEqual(day.drinks[1].kcal, 74.5605, accuracy: 1e-9)
        XCTAssertEqual(day.drinks[1].carbs, 0)
        // v9 gives every older drink no slot.
        XCTAssertEqual(day.drinks.map(\.slot), [nil, nil])
        XCTAssertEqual(day.drinksWithoutSlot.count, 2)
        XCTAssertEqual(day.totals.standardDrinks, (473 * 0.043 + 30 * 0.45) / 17.05, accuracy: 1e-9)
        // Oat Barista Blend 100 mL at 130/100 mL, coffee 2 × 15.02 g at
        // 9/100 g, then the two drinks.
        XCTAssertEqual(day.totals.foodKcal, 130 + 2 * 15.02 * 0.09 + 142.604297 + 74.5605, accuracy: 1e-5)
        XCTAssertEqual(day.entries(in: .breakfast).count, 2)
        let meals = try await database.reader.read { try MealsListRequest(query: "").fetch($0) }
        XCTAssertEqual(meals.map(\.meal.name), ["Cappa"])
    }

    /// The v5 export from the Simulator, saved 2026-12-13: Snacks deleted,
    /// a custom slot "Late Night Munchies" with two entries, and one Lunch
    /// entry, all on 2026-12-13. It has no hidden slot.
    func testV5FixtureKeepsItsSlots() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v5.sqlite" })
        try await importFixture(url)

        let slots = try database.mealSlots()
        XCTAssertEqual(slots.visible.map(\.name), ["Breakfast", "Lunch", "Dinner", "Late Night Munchies"])
        XCTAssertTrue(slots.hidden.isEmpty)
        let munchies = Slot(rawValue: "3760f399-caf0-4369-80d0-c310e9fb3dc6")
        XCTAssertEqual(slots.name(of: munchies), "Late Night Munchies")

        let day = try dayData(LocalDate(year: 2026, month: 12, day: 13))
        XCTAssertEqual(day.daySlots.map(\.name), ["Breakfast", "Lunch", "Dinner", "Late Night Munchies"])
        XCTAssertEqual(day.entries(in: munchies).map(\.name), ["Snacks", "Carbonated drinks"])
        XCTAssertEqual(day.entries(in: .lunch).map(\.name), ["Veggie Burger with Cheese"])
    }

    /// The v6 export from the Simulator, saved 2026-12-13: Week starts set
    /// to Monday; three entries on Sunday 2026-12-13 and one pre-logged on
    /// Tuesday 2026-12-15; the custom slot "Late Night Munchies" hidden.
    func testV6FixtureKeepsItsWeekStart() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v6.sqlite" })
        try await importFixture(url)

        XCTAssertEqual(try database.settings().weekStart, .monday)
        let count = try await database.reader.read { try LogEntry.fetchCount($0) }
        XCTAssertEqual(count, 4)

        let sunday = LocalDate(year: 2026, month: 12, day: 13)
        let week = try await database.reader.read { try WeekRequest(weekContaining: sunday, today: sunday).fetch($0) }.summary
        XCTAssertEqual(week.startDate, LocalDate(year: 2026, month: 12, day: 7))
        XCTAssertEqual(week.countedDays, 1)
        let next = try await database.reader.read {
            try WeekRequest(weekContaining: sunday.adding(days: 7), today: sunday).fetch($0)
        }.summary
        XCTAssertEqual(next.startDate, LocalDate(year: 2026, month: 12, day: 14))
        XCTAssertEqual(next.countedDays, 1, "the pre-logged Tuesday counts")
        XCTAssertEqual(next.avgFoodKcal, 390)
    }

    /// The v17 export from the Simulator, saved 2026-12-30 with `VACUUM INTO`:
    /// the v16 fixture opened by a v17 build. In the app, today's Lunch was
    /// saved as an everyday meal, an apple added to it in Settings with missed
    /// days on, and a wrap added to Dinner. The handled day was then set to
    /// 2026-12-27 with SQL, Trim reopened, and today's wrap deleted.
    func testV17FixtureKeepsEverydayMeals() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v17.sqlite" })
        try await importFixture(url)

        func december(_ day: Int) -> LocalDate { LocalDate(year: 2026, month: 12, day: day) }
        func names(_ day: Int, _ slot: Slot) throws -> [String] {
            try dayData(december(day)).entries(in: slot).map(\.name)
        }
        let lists = try await database.reader.read { try EverydayMealsRequest().fetch($0) }
        XCTAssertEqual(lists.map(\.id), [.lunch, .dinner])
        XCTAssertEqual(lists.map(\.fillsMissedDays), [true, false])
        XCTAssertEqual(lists.map { $0.items.map(\.food.name) }, [["Granola bar", "Apple"], ["Veggie Delite® Wrap"]])
        let handled = try await database.reader.read {
            try LocalDate.fetchAll($0, sql: "SELECT date FROM everyday_day ORDER BY date, meal_id")
        }
        XCTAssertEqual(handled, [27, 27, 28, 28, 29, 29, 30, 30].map(december))
        XCTAssertEqual(try names(29, .lunch), ["Granola bar", "Apple"])
        XCTAssertEqual(try names(29, .dinner), [])

        // The wrap deleted that day stays deleted; the next day has it.
        try database.addEverydayMeals(today: december(30))
        XCTAssertEqual(try names(30, .dinner), [])
        try database.addEverydayMeals(today: december(31))
        XCTAssertEqual(try names(31, .dinner), ["Veggie Delite® Wrap"])
    }

    /// The v16 export from the Simulator, saved 2026-12-26 with `VACUUM INTO`:
    /// the v15 fixture opened by a v16 build. In the app, exercise and steps
    /// were turned on with a step goal, and steps and a run were copied from
    /// Apple Health. The baseline, the run's ID and app, and a bookmark from a
    /// made-up phone were then set with SQL.
    func testV16FixtureKeepsSteps() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v16.sqlite" })
        try await importFixture(url)

        let date = LocalDate(year: 2026, month: 12, day: 26)
        let settings = try database.settings()
        XCTAssertEqual(settings.stepsSince, date)
        XCTAssertEqual(settings.stepBaseline, 4000)
        XCTAssertEqual(settings.stepGoal, 10_000)
        let day = try dayData(date)
        XCTAssertEqual(day.steps?.steps, 9462)
        XCTAssertEqual(day.steps?.everydaySteps, 6362)
        XCTAssertEqual(day.totals.stepKcal, 68)
        XCTAssertEqual(day.totals.exerciseKcal, 210 + 68)
    }

    /// The v15 export from the Simulator, saved 2026-12-25 with `VACUUM INTO`:
    /// the v14 fixture opened by a v15 build. In the app, macro goals were set
    /// and changed, and Health Canada targets turned on with a sex and birth
    /// year. The birth year, the last split and the one dated 2 days earlier
    /// were then set with SQL.
    func testV15FixtureKeepsMacroGoalsAndTargets() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v15.sqlite" })
        try await importFixture(url)

        let first = MacroGoals(protein: 25, fat: 30, carbs: 45)
        let second = MacroGoals(protein: 30, fat: 30, carbs: 40)
        XCTAssertEqual(try dayData(LocalDate(year: 2026, month: 12, day: 13)).macroGoals, first)
        XCTAssertEqual(try dayData(LocalDate(year: 2026, month: 12, day: 24)).macroGoals, first)
        let last = try dayData(LocalDate(year: 2026, month: 12, day: 25))
        XCTAssertEqual(last.macroGoals, second)
        XCTAssertEqual(try XCTUnwrap(last.macroTargets).protein, 142.5, accuracy: 1e-9)
        let settings = try database.settings()
        XCTAssertEqual(settings.macroGoals, second)
        XCTAssertEqual(settings.nutrientTargets(inYear: 2026)[.iron]?.amount, 18)
    }

    /// The v14 export from the Simulator, saved 2026-12-22 with `VACUUM INTO`:
    /// the v13 fixture opened by a v14 build, then a seltzer (355 mL, 5%) and
    /// 2 custom drinks (473 mL, 7%, 210.5 kcal each) added in the app.
    func testV14FixtureKeepsSeltzerAndCustomDrinks() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v14.sqlite" })
        try await importFixture(url)

        let day = try dayData(LocalDate(year: 2026, month: 12, day: 22))
        XCTAssertEqual(day.drinks.map(\.type), [.seltzer, .custom])
        XCTAssertEqual(day.drinks.map(\.title), ["Seltzer", "Custom"])
        XCTAssertEqual(day.drinks.map(\.count), [1, 2])
        XCTAssertEqual(day.drinks[0].kcal, 106.55325, accuracy: 1e-6)
        XCTAssertEqual(day.drinks[1].kcal, 421)
        XCTAssertEqual(day.drinks[1].carbs, 13.816735, accuracy: 1e-6)
        // The drinks from before v14 came through its rebuild, slot included.
        let older = try dayData(LocalDate(year: 2026, month: 12, day: 14))
        XCTAssertEqual(older.drinks.map(\.type), [.beer, .wine])
        XCTAssertEqual(older.drinks.map(\.slot), [.dinner, nil])
    }

    /// The v13 export from the Simulator, saved 2026-12-21 with `VACUUM INTO`:
    /// the v12 fixture imported by a v13 build. In the app, weight and body fat
    /// were turned on, two weigh-ins typed and the starting date set. The rest
    /// was inserted with SQL, as the Simulator has no Withings scale: a pair, a
    /// weight taken in Tokyo, a deleted pair, a deleted weight that is gone
    /// from Health too, the Apple Health switch and two bookmarks. Those carry
    /// a made-up phone ID, so on any phone the next sync reads everything.
    func testV13FixtureKeepsWeight() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v13.sqlite" })
        try await importFixture(url)

        func id(_ n: Int) -> String { "B1000000-0000-4000-8000-00000000000\(n)" }
        func december(_ day: Int) -> LocalDate { LocalDate(year: 2026, month: 12, day: day) }
        let data = try await database.reader.read { try WeightRequest().fetch($0) }
        XCTAssertEqual(data.weighIns.map(\.date), [december(21), december(21), december(20), december(10)])
        XCTAssertEqual(data.weighIns.map(\.weight?.value), [82.1, 82.45, 82.9, 84.35])
        XCTAssertEqual(data.weighIns.map(\.bodyFat?.value), [nil, 21.3, 21.5, nil])
        XCTAssertEqual(data.weighIns.map(\.takenAt), [1_797_884_760, 1_797_884_700, 1_797_768_000, 1_796_857_200])
        XCTAssertEqual(data.weighIns.map(\.utcOffset), [-18_000, -18_000, -18_000, 32_400])
        XCTAssertEqual(data.weighIns.map(\.sourceName), [nil, nil, "Withings", "Withings"])
        XCTAssertEqual(data.weighIns.map(\.sourceId), [nil, nil, "com.withings.wiScaleNG", "com.withings.wiScaleNG"])
        XCTAssertEqual(data.weighIns.map(\.weight?.healthUuid), [nil, nil, id(1), id(3)])
        XCTAssertEqual(data.weighIns.map(\.bodyFat?.healthUuid), [nil, nil, id(2), nil])
        XCTAssertEqual(data.settings.weightStart, december(10))
        XCTAssertTrue(data.settings.weightEnabled)
        XCTAssertTrue(data.settings.bodyFatEnabled)
        XCTAssertTrue(data.settings.weightHealth)

        func deleted(_ n: Int, _ kind: WeightKind, _ day: Int, _ takenAt: Double, gone: Bool = false) -> DeletedReading {
            DeletedReading(
                healthUuid: id(n), kind: kind, date: december(day), sourceId: "com.withings.wiScaleNG",
                sourceName: "Withings", takenAt: takenAt, utcOffset: -18_000, isGoneFromHealth: gone)
        }
        let kept = try await database.reader.read { try DeletedReading.order(Column("health_uuid")).fetchAll($0) }
        XCTAssertEqual(kept, [
            deleted(4, .weight, 18, 1_797_595_200),
            deleted(5, .bodyFat, 18, 1_797_595_200),
            deleted(6, .weight, 17, 1_797_508_800, gone: true),
        ])
        let restorable = try await database.reader.read { try DeletedReadingsRequest().fetch($0) }
        XCTAssertEqual(restorable.map(\.weight?.healthUuid), [id(4)], "the one gone from Health isn't offered")
        XCTAssertEqual(restorable.map(\.bodyFat?.healthUuid), [id(5)])

        for (kind, bookmark) in [(WeightKind.weight, "FIXTURE-PHONE:d2VpZ2h0"), (.bodyFat, "FIXTURE-PHONE:Ym9keSBmYXQ=")] {
            let state = try XCTUnwrap(database.weightSyncState(for: kind))
            XCTAssertEqual(state.anchor, bookmark)
            XCTAssertNil(HealthBookmark.decode(state.anchor, device: "another phone"))
        }
        XCTAssertEqual(try database.healthEntries().count, 2, "the v12 fixture's workouts")
    }

    /// The v12 export from the Simulator, saved 2026-12-19 with `VACUUM INTO`:
    /// the v11 fixture opened by a v12 build, then three workouts inserted
    /// with SQL, as the Simulator has none from these apps: a Fitness HIIT, a
    /// Garmin Cardio that overlaps it, and a Garmin Run. In the app, the Run
    /// was deleted and the Cardio chosen with "Count this one". Last, the
    /// `health_since` setting was inserted: midnight that day in Toronto.
    func testV12FixtureKeepsWorkouts() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v12.sqlite" })
        try await importFixture(url)

        XCTAssertEqual(try database.settings().healthSince, Date(timeIntervalSince1970: 1_797_656_400))
        let day = try dayData(LocalDate(year: 2026, month: 12, day: 19))
        let workouts = try database.healthEntries()
        XCTAssertEqual(workouts.map(\.description), ["Cardio", "HIIT"], "in start order")
        XCTAssertEqual(workouts.map(\.healthUuid), [
            "A1000000-0000-4000-8000-000000000002", "A1000000-0000-4000-8000-000000000001",
        ])
        XCTAssertEqual(workouts.map(\.sourceId), ["com.garmin.connect.mobile", "com.apple.Fitness"])
        XCTAssertEqual(workouts.map(\.sourceName), ["Garmin Connect", "Fitness"])
        XCTAssertEqual(workouts.map(\.startAt), [1_797_681_480, 1_797_681_600])
        XCTAssertEqual(workouts.map(\.endAt), [1_797_683_580, 1_797_683_400])
        XCTAssertEqual(workouts.map(\.kcalEdited), [false, false])
        XCTAssertEqual(workouts.map(\.preferred), [true, false])
        XCTAssertEqual(day.totals.exerciseKcal, 260, "only the chosen workout counts")
        XCTAssertEqual(day.deletedWorkouts, [DeletedWorkout(
            healthUuid: "A1000000-0000-4000-8000-000000000003", date: LocalDate(year: 2026, month: 12, day: 19),
            description: "Run", sourceName: "Garmin Connect", startAt: 1_797_685_200, endAt: 1_797_687_300)])
        XCTAssertEqual(try database.settings().goalKcal, 1900)
    }

    /// The v11 export from the Simulator, saved 2026-12-17 with `VACUUM INTO`:
    /// the v10 fixture with a `goal_kcal` setting of 2,000 added, opened by a
    /// v11 build, which moved the goal to a `goal_change` row dated the day
    /// before (2026-12-16). Then the goal was set to 1,900 in Settings on
    /// 2026-12-17.
    func testV11FixtureKeepsGoalHistory() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v11.sqlite" })
        try await importFixture(url)

        let goals = try await database.reader.read { try GoalHistory.fetch($0) }
        XCTAssertEqual(goals.changes, [
            GoalHistory.Change(effectiveDate: LocalDate(year: 2026, month: 12, day: 16), goalKcal: 2000),
            GoalHistory.Change(effectiveDate: LocalDate(year: 2026, month: 12, day: 17), goalKcal: 1900),
        ])
        XCTAssertEqual(goals.goal(on: LocalDate(year: 2026, month: 12, day: 13)), 2000, "a logged day before both")
        XCTAssertEqual(goals.goal(on: LocalDate(year: 2026, month: 12, day: 16)), 2000)
        XCTAssertEqual(goals.goal(on: LocalDate(year: 2026, month: 12, day: 17)), 1900)
        XCTAssertEqual(try database.settings().goalKcal, 1900)
        let leftover = try await database.reader.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM setting WHERE key = 'goal_kcal'")
        }
        XCTAssertEqual(leftover, 0)
    }

    /// The v10 export from the Simulator, saved 2026-12-17 with `VACUUM INTO`:
    /// the v9 data opened by a v10 build, which moved Cola (CNF) and the
    /// Harvey's Veggie Burger to Logged foods, leaving the typed Granola bar
    /// as the only listed food. The other foods were already in Logged foods.
    /// Then the recipe "Porridge" was made with a CNF Banana from search,
    /// which stays in Logged foods.
    func testV10FixtureListsOnlyTypedFoods() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v10.sqlite" })
        try await importFixture(url)

        let listed = try await database.reader.read { try SavedFoodsListRequest(query: "", scope: .listed).fetch($0) }
        XCTAssertEqual(listed.map(\.food.name), ["Granola bar"])
        let logged = try await database.reader.read { try SavedFoodsListRequest(query: "", scope: .logged).fetch($0) }
        XCTAssertTrue(logged.map(\.food.name).contains("Banana"))
        let recipes = try await database.reader.read { try MealsListRequest(query: "", recipes: true).fetch($0) }
        XCTAssertEqual(recipes.map(\.meal.name), ["Porridge"])
        XCTAssertEqual(recipes.first?.items.map(\.food.name), ["Banana"])
    }

    /// The v9 export from the Simulator, saved 2026-12-14 with `VACUUM INTO`:
    /// the v8 data opened by a v9 build, with alcohol turned on, then a
    /// regular beer (341 mL, 5%) added to Dinner with "Add drink…" and a red
    /// wine (142 mL, 12%) added from the Alcohol section with no slot.
    func testV9FixtureKeepsDrinkSlots() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v9.sqlite" })
        try await importFixture(url)

        XCTAssertTrue(try database.settings().alcoholEnabled)
        let day = try dayData(LocalDate(year: 2026, month: 12, day: 14))
        XCTAssertEqual(day.drinks.map(\.type), [.beer, .wine])
        XCTAssertEqual(day.drinks.map(\.slot), [.dinner, nil])
        XCTAssertEqual(day.drinks(in: .dinner).map(\.subtype), ["regular"])
        XCTAssertEqual(day.drinksWithoutSlot.map(\.subtype), ["red"])
        XCTAssertEqual(day.totals.standardDrinks, (341 * 0.05 + 142 * 0.12) / 17.05, accuracy: 1e-9)
        XCTAssertEqual(day.totals.foodKcal, day.drinks[0].kcal + day.drinks[1].kcal, accuracy: 1e-9)
        let entries = try await database.reader.read { try LogEntry.fetchCount($0) }
        XCTAssertEqual(entries, 8)
    }

    /// The v8 export from the Simulator, saved 2026-12-14: the v7 data
    /// opened by a v8 build, which filled in the CNF Snacks, Cola and Apple.
    /// Track nutrients is on with Iron hidden. A typed "Granola bar" (sodium
    /// 150 mg, fibre 3 g, vitamin C 6 mg per bar) and the Subway Veggie
    /// Delite Wrap (calcium and iron given as %DV) were logged.
    func testV8FixtureKeepsNutrients() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v8.sqlite" })
        try await importFixture(url)

        let settings = try database.settings()
        XCTAssertTrue(settings.nutrientsEnabled)
        XCTAssertEqual(settings.hiddenNutrients, [.iron])
        let entries = try await database.reader.read { try LogEntry.order(Column("id")).fetchAll($0) }
        let byName = Dictionary(entries.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let bar = try XCTUnwrap(byName["Granola bar"])
        XCTAssertEqual(bar.sodium, 150)
        XCTAssertEqual(bar.fibre, 3)
        XCTAssertEqual(bar.vitaminC, 6)
        XCTAssertNil(bar.iron)
        let wrap = try XCTUnwrap(byName["Veggie Delite® Wrap"])
        XCTAssertEqual(wrap.calcium, 130)
        XCTAssertEqual(wrap.iron, 3.6)
        XCTAssertEqual(byName["Apple"]?.vitaminC, 4.6)
        // Logged from a restaurant before v8: unknown, and nothing fills it in.
        XCTAssertNil(byName["Fries (Kids)"]?.sodium)
        XCTAssertEqual(entries.count, 8)
    }

    /// The v7 export from the Simulator, saved 2026-12-13. The v6 data
    /// migrated: the restaurant Veggie Burger (`manual`) became listed, and
    /// the CNF Snacks and Cola didn't. Cola was then moved to Foods with a
    /// swipe. After the upgrade, a CNF Apple and the restaurant Fries (Kids)
    /// were logged from search, so they're in Logged foods. No food was typed
    /// into the form, and there are no meals. Import then runs v10, which
    /// moves Cola (CNF) and the Veggie Burger (a Harvey's item) to Logged
    /// foods too, so the Foods tab lists none of them.
    func testV7FixtureKeepsListedFoods() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v7.sqlite" })
        try await importFixture(url)

        let listed = try await database.reader.read { try SavedFoodsListRequest(query: "", scope: .listed).fetch($0) }
        XCTAssertEqual(listed, [])
        let logged = try await database.reader.read { try SavedFoodsListRequest(query: "", scope: .logged).fetch($0) }
        XCTAssertEqual(
            Set(logged.map(\.food.name)), ["Snacks", "Apple", "Fries (Kids)", "Cola", "Veggie Burger with Cheese"])
        let count = try await database.reader.read { try LogEntry.fetchCount($0) }
        XCTAssertEqual(count, 6)
    }

    /// The v2 export from the Simulator, saved 2026-12-09: the meal "Cappa",
    /// with a mL item and a portion item, and two log entries.
    func testV2FixtureKeepsItsMeal() async throws {
        let url = try XCTUnwrap(try Self.fixtureURLs().first { $0.lastPathComponent == "v2.sqlite" })
        try await importFixture(url)

        let meals = try await database.reader.read { try MealsListRequest(query: "").fetch($0) }
        XCTAssertEqual(meals.map(\.meal.name), ["Cappa"])
        let items = try XCTUnwrap(meals.first).items
        XCTAssertEqual(items.map(\.food.name), ["Oat Barista Blend", "Coffee"])
        XCTAssertEqual(items.map(\.item.amountUnit), [.base, .portion(label: "15 ml", amount: 15.02)])
        XCTAssertEqual(items.map(\.item.quantity), [100, 2])
        XCTAssertEqual(items.map(\.item.basis), [.ml, .g])
        XCTAssertTrue(try XCTUnwrap(meals.first).canLog)
        let entryCount = try await database.reader.read { try LogEntry.fetchCount($0) }
        XCTAssertEqual(entryCount, 2)
    }
}

/// Counts calls from a `@Sendable` closure.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func increment() {
        lock.withLock { count += 1 }
    }
}
