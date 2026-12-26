import XCTest
@testable import Trim

@MainActor
final class AppStateTests: XCTestCase {
    private let monday = LocalDate(year: 2026, month: 12, day: 7)
    private let tuesday = LocalDate(year: 2026, month: 12, day: 8)

    func testDayChangeMovesSelectedDateWhenItWasToday() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.dayChanged(to: tuesday)
        XCTAssertEqual(state.today, tuesday)
        XCTAssertEqual(state.selectedDate, tuesday)
    }

    func testDayChangeLeavesAnotherSelectedDay() {
        let state = AppState(today: monday, signingExpiry: nil)
        let lastFriday = LocalDate(year: 2026, month: 12, day: 4)
        state.selectedDate = lastFriday
        state.dayChanged(to: tuesday)
        XCTAssertEqual(state.today, tuesday)
        XCTAssertEqual(state.selectedDate, lastFriday)
    }

    func testANewerFileReplacesOneStillOpenAndAResetClearsIt() throws {
        let state = AppState(today: monday, signingExpiry: nil)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func open(_ name: String, _ text: String) throws {
            let url = folder.appending(path: name)
            try Data(text.utf8).write(to: url)
            state.open(url)
        }

        try open("bad.trimfood", "not JSON")
        guard case .failure = state.openedFile?.result else { return XCTFail("Should fail") }
        let food = #"{"version":1,"food":{"name":"Egg","source":"manual","basis":"g","nutrients":{"kcal":155},"portions":[]}}"#
        try open("egg.trimfood", food)
        XCTAssertEqual(try state.openedFile?.result.get().name, "Egg")

        state.open(try XCTUnwrap(URL(string: "https://example.com/egg.trimfood")))
        XCTAssertEqual(try state.openedFile?.result.get().name, "Egg", "Only files are opened")

        state.factoryReset()
        XCTAssertNil(state.openedFile)
    }

    func testRefreshTodayUsesTheClock() throws {
        let toronto = Calendar.gregorian(timeZone: TimeZone(identifier: "America/Toronto")!)
        let state = AppState(today: monday, signingExpiry: nil)
        let afterMidnight = try XCTUnwrap(toronto.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 0, minute: 5)))
        state.refreshToday(calendar: toronto, now: afterMidnight)
        XCTAssertEqual(state.today, tuesday)
        XCTAssertEqual(state.selectedDate, tuesday)
    }

    func testPagingTheWeekMovesSevenDaysAndLeavesTheDay() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.pageWeek(by: -1)
        XCTAssertEqual(state.weekDate, LocalDate(year: 2026, month: 11, day: 30))
        state.pageWeek(by: 2)
        XCTAssertEqual(state.weekDate, LocalDate(year: 2026, month: 12, day: 14))
        XCTAssertEqual(state.selectedDate, monday)
        XCTAssertEqual(state.today, monday)
    }

    func testOpeningADayInTheWeekKeepsTheWeek() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.selectedDate = LocalDate(year: 2026, month: 12, day: 3)
        XCTAssertEqual(state.weekDate, monday)
    }

    func testFactoryResetGoesBackToToday() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.selectedTab = .settings
        state.selectedDate = LocalDate(year: 2026, month: 11, day: 20)
        state.pageWeek(by: -2)
        let generation = state.dataGeneration

        state.factoryReset()

        XCTAssertEqual(state.selectedTab, .day)
        XCTAssertEqual(state.selectedDate, monday)
        XCTAssertEqual(state.weekDate, monday)
        XCTAssertEqual(state.dataGeneration, generation + 1)
    }

    func testSelectingWeekShowsTheLastSevenDays() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.selectedTab = .week
        state.pageWeek(by: -2)
        state.selectedDate = LocalDate(year: 2026, month: 11, day: 20)
        state.selectedTab = .day
        state.selectedTab = .week
        XCTAssertEqual(state.weekDate, monday)
    }

    func testWeekIgnoresDaySwipedIntoTheFuture() {
        let state = AppState(today: monday, signingExpiry: nil)
        for _ in 0..<10 { state.selectedDate = state.selectedDate.adding(days: 1) }
        for _ in 0..<10 { state.selectedDate = state.selectedDate.adding(days: -1) }
        state.selectedTab = .week
        XCTAssertEqual(state.weekDate, monday)
    }

    func testPagingStaysWhileOnWeek() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.selectedTab = .week
        state.pageWeek(by: -1)
        state.selectedTab = .week
        XCTAssertEqual(state.weekDate, LocalDate(year: 2026, month: 11, day: 30))
    }

    func testDayChangeMovesTheWeekWhenItEndedToday() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.selectedDate = LocalDate(year: 2026, month: 12, day: 4)
        state.dayChanged(to: tuesday)
        XCTAssertEqual(state.weekDate, tuesday)
    }

    func testDayChangeLeavesAnEarlierWeek() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.pageWeek(by: -2)
        state.dayChanged(to: tuesday)
        XCTAssertEqual(state.selectedDate, tuesday)
        XCTAssertEqual(state.weekDate, LocalDate(year: 2026, month: 11, day: 23))
    }

    func testDataReplacedIncreasesGeneration() {
        let state = AppState(today: monday, signingExpiry: nil)
        state.dataReplaced()
        state.dataReplaced()
        XCTAssertEqual(state.dataGeneration, 2)
    }
}
