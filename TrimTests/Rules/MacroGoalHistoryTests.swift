import XCTest
@testable import Trim

final class MacroGoalHistoryTests: XCTestCase {
    private let day = LocalDate(year: 2026, month: 12, day: 14)

    func testGrams() {
        let grams = MacroGoals(protein: 30, fat: 30, carbs: 40).grams(forKcal: 2000)
        XCTAssertEqual(grams.protein, 150, accuracy: 1e-9)
        XCTAssertEqual(grams.fat, 600.0 / 9, accuracy: 1e-9)
        XCTAssertEqual(grams.carbs, 200, accuracy: 1e-9)

        let allFat = MacroGoals(protein: 0, fat: 100, carbs: 0).grams(forKcal: 1800)
        XCTAssertEqual(allFat, MacroGrams(protein: 0, fat: 200, carbs: 0))
    }

    func testValidity() {
        XCTAssertTrue(MacroGoals.starting.isValid)
        XCTAssertTrue(MacroGoals(protein: 0, fat: 100, carbs: 0).isValid)
        XCTAssertFalse(MacroGoals(protein: 30, fat: 30, carbs: 39).isValid, "99")
        XCTAssertFalse(MacroGoals(protein: 30, fat: 30, carbs: 41).isValid, "101")
        XCTAssertFalse(MacroGoals(protein: -10, fat: 60, carbs: 50).isValid)
        XCTAssertFalse(MacroGoals(protein: 110, fat: -10, carbs: 0).isValid)
    }

    func testGoalsOnADate() {
        let first = MacroGoals(protein: 30, fat: 30, carbs: 40)
        let second = MacroGoals(protein: 40, fat: 20, carbs: 40)
        let history = MacroGoalHistory(changes: [
            .init(effectiveDate: day, goals: first),
            .init(effectiveDate: day.adding(days: 3), goals: second),
            .init(effectiveDate: day.adding(days: 6), goals: nil),
        ])
        XCTAssertEqual(history.goals(on: day.adding(days: -30)), first, "before the first change")
        XCTAssertEqual(history.goals(on: day), first)
        XCTAssertEqual(history.goals(on: day.adding(days: 2)), first)
        XCTAssertEqual(history.goals(on: day.adding(days: 3)), second)
        XCTAssertNil(history.goals(on: day.adding(days: 6)), "turned off")
        XCTAssertNil(history.current)
        XCTAssertNil(MacroGoalHistory(changes: []).goals(on: day))
    }
}
