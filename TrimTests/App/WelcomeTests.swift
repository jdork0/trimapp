import XCTest
@testable import Trim

@MainActor
final class WelcomeTests: XCTestCase {
    private var folder: URL!
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "WelcomeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        suite = folder.lastPathComponent
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private var isPending: Bool { defaults.bool(forKey: Welcome.pendingKey) }

    private func launch() throws {
        Welcome.checkFirstLaunch(directory: folder, defaults: defaults)
        _ = try AppDatabase.openPersonal(directory: folder)
    }

    func testShowsWhenTheFolderIsEmpty() {
        Welcome.checkFirstLaunch(directory: folder, defaults: defaults)
        XCTAssertTrue(isPending)
    }

    func testShowsWhenThereIsNoFolder() {
        Welcome.checkFirstLaunch(directory: folder.appending(path: "missing"), defaults: defaults)
        XCTAssertTrue(isPending)
    }

    func testIsNotShownToSomeoneUpdating() throws {
        _ = try AppDatabase.openPersonal(directory: folder)
        Welcome.checkFirstLaunch(directory: folder, defaults: defaults)
        XCTAssertFalse(isPending)
    }

    func testComesBackWhenTheAppIsClosedBeforeContinue() throws {
        try launch()
        try launch()
        XCTAssertTrue(isPending)
    }

    func testIsNotShownAgainAfterContinue() throws {
        try launch()
        defaults.set(false, forKey: Welcome.pendingKey)
        try launch()
        XCTAssertFalse(isPending)
    }

    // MARK: Exercise starts off

    func testExerciseStartsOffOnANewInstall() throws {
        let database = try AppDatabase.inMemory()
        defaults.set(true, forKey: Welcome.pendingKey)
        try Welcome.startWithExerciseOff(database, defaults: defaults)
        XCTAssertEqual(try database.settings(), AppSettings(goalKcal: nil, exerciseMode: .off))
    }

    /// Turned on, then the app closed before Continue.
    func testExerciseTurnedOnIsKeptAtTheNextLaunch() throws {
        let database = try AppDatabase.inMemory()
        defaults.set(true, forKey: Welcome.pendingKey)
        try Welcome.startWithExerciseOff(database, defaults: defaults)
        try database.setExerciseMode(.addsToBudget)
        try Welcome.startWithExerciseOff(database, defaults: defaults)
        XCTAssertEqual(try database.settings().exerciseMode, .addsToBudget)
    }

    func testExerciseStaysOnForSomeoneUpdating() throws {
        let database = try AppDatabase.inMemory()
        try Welcome.startWithExerciseOff(database, defaults: defaults)
        XCTAssertEqual(try database.settings().exerciseMode, .addsToBudget)
    }

    func testAFactoryResetShowsTheScreenWithExerciseOff() throws {
        let database = try AppDatabase.openPersonal(directory: folder)
        try database.setExerciseMode(.addsToBudget)
        defaults.set(false, forKey: Welcome.pendingKey)

        try BackupService(database: database, snapshotURL: folder.appending(path: "pre-import.sqlite")).factoryReset()
        defaults.removeAllValues(inDomain: suite)
        try Welcome.startAgain(database, defaults: defaults)

        XCTAssertTrue(isPending)
        XCTAssertEqual(try database.settings(), AppSettings(goalKcal: nil, exerciseMode: .off))
    }

    // MARK: The daily goal field, shared with Settings

    func testAnEmptyGoalIsNone() {
        XCTAssertEqual(SettingsView.typedGoal(""), .none)
        XCTAssertEqual(SettingsView.typedGoal("  "), .none)
    }

    func testAGoalNotAboveZeroIsRefused() {
        for text in ["0", "\(0.04.formatted())", "-5", "abc"] {
            XCTAssertEqual(SettingsView.typedGoal(text), .refused("Enter a goal above 0"), text)
        }
    }

    func testAGoalIsReadAsTheFieldShowsIt() throws {
        XCTAssertEqual(SettingsView.typedGoal(" 1800 "), .value(1800))
        let typed = 1800.55
        let shown = SettingsView.fieldString(typed)
        XCTAssertEqual(
            SettingsView.typedGoal(typed.formatted(.number.grouping(.never))),
            .value(try XCTUnwrap(Format.parse(shown))))
        XCTAssertNotEqual(Format.parse(shown), typed)
    }
}
