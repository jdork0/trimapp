import XCTest
@testable import Trim

final class DayTotalsTests: XCTestCase {
    private let day = LocalDate(year: 2026, month: 12, day: 8)

    private func food(kcal: Double, protein: Double?, grams: Double) -> LogEntry {
        LogEntry(
            date: day, slot: .lunch, createdAt: 0, kind: .food, foodId: 1, name: "Food", source: .manual,
            basis: .g, kcal: kcal, protein: protein, fat: 1, carbs: 10, quantity: grams, unitCode: "base")
    }

    private func quick(kcal: Double) -> LogEntry {
        LogEntry(
            date: day, slot: .snacks, createdAt: 0, kind: .quick, name: "Quick add", basis: .serving,
            kcal: kcal, protein: 0, fat: 0, carbs: 0, quantity: 1, unitCode: "serving")
    }

    private func exercise(_ kcal: Double) -> ExerciseEntry {
        ExerciseEntry(date: day, description: "Walk", kcal: kcal, createdAt: 0)
    }

    private func drink(abv: Double, volume: Double, count: Int, kcal: Double, carbs: Double) -> DrinkEntry {
        DrinkEntry(
            date: day, createdAt: 0, type: .beer, subtype: "regular", abv: abv, volumeMl: volume, count: count,
            kcal: kcal, carbs: carbs)
    }

    func testDrinksAddKcalCarbsAndStandardDrinks() {
        let totals = DayTotals.compute(
            entries: [food(kcal: 100, protein: 5, grams: 100)], exercise: [],
            drinks: [drink(abv: 5, volume: 341, count: 2, kcal: 287, carbs: 24.5), drink(abv: 40, volume: 43, count: 1, kcal: 95, carbs: 0)])
        XCTAssertEqual(totals.foodKcal, 100 + 287 + 95, accuracy: 1e-9)
        XCTAssertEqual(totals.carbs, 10 + 24.5, accuracy: 1e-9)
        XCTAssertEqual(totals.protein, 5, accuracy: 1e-9)
        XCTAssertEqual(totals.fat, 1, accuracy: 1e-9)
        XCTAssertEqual(totals.standardDrinks, 2 + 43 * 0.4 / 17.05, accuracy: 1e-9)
    }

    /// Unknown counts as 0 in every sum (TODO item 5).
    func testUnknownProteinAddsZero() {
        let totals = DayTotals.compute(
            entries: [food(kcal: 100, protein: 5, grams: 200), food(kcal: 50, protein: nil, grams: 100)],
            exercise: [])
        XCTAssertEqual(totals.foodKcal, 250, accuracy: 1e-9)
        XCTAssertEqual(totals.protein, 10, accuracy: 1e-9)
        XCTAssertEqual(totals.fat, 3, accuracy: 1e-9)
        XCTAssertEqual(totals.carbs, 30, accuracy: 1e-9)
    }

    func testQuickAddAddsKcalAndZeroMacros() {
        let totals = DayTotals.compute(entries: [food(kcal: 100, protein: 5, grams: 100), quick(kcal: 300)], exercise: [])
        XCTAssertEqual(totals.foodKcal, 400, accuracy: 1e-9)
        XCTAssertEqual(totals.protein, 5)
        XCTAssertEqual(totals.fat, 1)
        XCTAssertEqual(totals.carbs, 10)
    }

    /// 4,000 steps above the baseline at 0.025 are 100 kcal, less the typed 30.
    func testStepsAddToExercise() {
        let steps = DaySteps(
            date: LocalDate(year: 2026, month: 12, day: 8), steps: 9000, everydaySteps: 9000, kcalPerStep: 0.025)
        let totals = DayTotals.compute(entries: [quick(kcal: 500)], exercise: [exercise(30)], steps: steps)
        XCTAssertEqual(totals.stepKcal, 70)
        XCTAssertEqual(totals.exerciseKcal, 100)
        XCTAssertEqual(totals.netKcal, 400)
        XCTAssertEqual(totals.countedExercise(mode: .addsToBudget, percent: 50), 50)
        XCTAssertEqual(totals.countedExercise(mode: .addsToBudget, maxKcal: 80), 80)
        XCTAssertEqual(totals.countedExercise(mode: .trackedOnly), 0)
        let raised = DayTotals.compute(entries: [], exercise: [], steps: steps, stepBaseline: 9000)
        XCTAssertEqual(raised.exerciseKcal, 0)
    }

    /// A synced workout's steps are already left out, so it isn't taken off.
    func testSyncedWorkoutsAreNotTakenOffSteps() {
        let steps = DaySteps(
            date: LocalDate(year: 2026, month: 12, day: 8), steps: 9000, everydaySteps: 9000, kcalPerStep: 0.025)
        let totals = DayTotals.compute(entries: [], exercise: [HealthFixtures.workout().entry], steps: steps)
        XCTAssertEqual(totals.exerciseKcal, 310)
    }

    func testRemainingForEachModeAndWithoutGoal() {
        let totals = DayTotals.compute(entries: [quick(kcal: 1500)], exercise: [exercise(200), exercise(100)])
        XCTAssertEqual(totals.exerciseKcal, 300)
        XCTAssertEqual(totals.remaining(goal: 2000, mode: .addsToBudget), 800)
        XCTAssertEqual(totals.remaining(goal: 2000, mode: .trackedOnly), 500)
        XCTAssertNil(totals.remaining(goal: nil, mode: .addsToBudget))
    }

    /// Goal 1,500 and no food: remaining is 1,500 plus the counted exercise.
    func testRemainingWithExerciseLimits() {
        func remaining(_ exercise: Double, percent: Double?, max: Double?) -> Double? {
            DayTotals.compute(entries: [], exercise: [self.exercise(exercise)])
                .remaining(goal: 1500, mode: .addsToBudget, percent: percent, maxKcal: max)
        }
        // Percentage only.
        XCTAssertEqual(remaining(600, percent: 50, max: nil), 1800)
        // Maximum only: reached, and not reached.
        XCTAssertEqual(remaining(600, percent: nil, max: 300), 1800)
        XCTAssertEqual(remaining(200, percent: nil, max: 300), 1700)
        // Both: the percentage applies first, then the maximum.
        XCTAssertEqual(remaining(400, percent: 50, max: 300), 1700)
        XCTAssertEqual(remaining(600, percent: 50, max: 300), 1800)
        XCTAssertEqual(remaining(1000, percent: 50, max: 300), 1800)
        // No limits: all of it counts.
        XCTAssertEqual(remaining(600, percent: nil, max: nil), 2100)
    }

    /// 0.1 + 1.3 is 1.4000000000000001, and `× 100 / 100` gives 1.4: with no
    /// percentage, all of it must still count.
    func testNoPercentageCountsTheExactTotal() {
        let totals = DayTotals.compute(entries: [], exercise: [exercise(0.1), exercise(1.3)])
        XCTAssertEqual(totals.countedExercise(mode: .addsToBudget), totals.exerciseKcal)
        XCTAssertEqual(totals.countedExercise(mode: .addsToBudget, maxKcal: 300), totals.exerciseKcal)
    }

    func testExerciseLimitsChangeNothingWithoutExerciseOrGoalOrWhenTrackedOnly() {
        let none = DayTotals.compute(entries: [quick(kcal: 500)], exercise: [])
        XCTAssertEqual(none.remaining(goal: 1500, mode: .addsToBudget, percent: 50, maxKcal: 300), 1000)
        XCTAssertEqual(none.countedExercise(mode: .addsToBudget, percent: 50, maxKcal: 300), 0)

        let some = DayTotals.compute(entries: [quick(kcal: 500)], exercise: [exercise(600)])
        XCTAssertNil(some.remaining(goal: nil, mode: .addsToBudget, percent: 50, maxKcal: 300))
        XCTAssertEqual(some.remaining(goal: 1500, mode: .trackedOnly, percent: 50, maxKcal: 300), 1000)
        XCTAssertEqual(some.countedExercise(mode: .trackedOnly, percent: 50, maxKcal: 300), 0)
        XCTAssertEqual(some.countedExercise(mode: .off, percent: 50, maxKcal: 300), 0)
    }

    func testNetIsFoodMinusExercise() {
        XCTAssertEqual(DayTotals.compute(entries: [quick(kcal: 1500)], exercise: [exercise(200), exercise(100)]).netKcal, 1200)
        XCTAssertEqual(DayTotals.compute(entries: [quick(kcal: 1500)], exercise: []).netKcal, 1500)
        XCTAssertEqual(DayTotals.compute(entries: [], exercise: [exercise(500)]).netKcal, -500)
    }

    func testEmptyDay() {
        XCTAssertEqual(DayTotals.compute(entries: [], exercise: []), .empty)
    }
}
