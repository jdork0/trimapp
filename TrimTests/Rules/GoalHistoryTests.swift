import XCTest
@testable import Trim

final class GoalHistoryTests: XCTestCase {
    private func date(_ day: Int, month: Int = 12) -> LocalDate {
        LocalDate(year: 2026, month: month, day: day)
    }

    private func history(_ changes: (LocalDate, Double?)...) -> GoalHistory {
        GoalHistory(changes: changes.map { GoalHistory.Change(effectiveDate: $0.0, goalKcal: $0.1) })
    }

    func testNoChangesGivesNoGoal() {
        XCTAssertNil(GoalHistory.empty.goal(on: date(10)))
        XCTAssertNil(GoalHistory.empty.current)
    }

    /// The example in the design doc: 2,200 from Dec 1, 1,900 from Dec 18.
    func testEachDateUsesTheLatestChangeOnOrBeforeIt() {
        let goals = history((date(1), 2200), (date(18), 1900))
        XCTAssertEqual(goals.goal(on: date(20, month: 11)), 2200, "before the first change uses the first")
        XCTAssertEqual(goals.goal(on: date(1)), 2200)
        XCTAssertEqual(goals.goal(on: date(10)), 2200, "between changes uses the earlier one")
        XCTAssertEqual(goals.goal(on: date(17)), 2200)
        XCTAssertEqual(goals.goal(on: date(18)), 1900, "the change date itself uses the new goal")
        XCTAssertEqual(goals.goal(on: date(25)), 1900)
        XCTAssertEqual(goals.current, 1900)
    }

    func testAClearedGoalGivesNoneFromItsDate() {
        let goals = history((date(1), 2000), (date(5), nil), (date(10), 1800))
        XCTAssertEqual(goals.goal(on: date(4)), 2000)
        XCTAssertNil(goals.goal(on: date(5)))
        XCTAssertNil(goals.goal(on: date(9)))
        XCTAssertEqual(goals.goal(on: date(10)), 1800)
        XCTAssertEqual(goals.current, 1800)

        let cleared = history((date(1), 2000), (date(5), nil))
        XCTAssertNil(cleared.current)
        XCTAssertEqual(cleared.goal(on: date(3)), 2000, "earlier days keep their goal")
    }

    func testAFirstChangeThatClearsGivesNoGoalBeforeIt() {
        let goals = history((date(5), nil))
        XCTAssertNil(goals.goal(on: date(1)))
        XCTAssertNil(goals.goal(on: date(5)))
    }
}
