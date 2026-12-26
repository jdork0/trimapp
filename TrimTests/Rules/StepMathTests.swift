import XCTest
@testable import Trim

final class StepMathTests: XCTestCase {
    private func day(steps: Int, everyday: Int? = nil, rate: Double = 0.025) -> DaySteps {
        DaySteps(
            date: LocalDate(year: 2026, month: 12, day: 8), steps: steps, everydaySteps: everyday ?? steps,
            kcalPerStep: rate)
    }

    func testKcalPerStepUsesTheWalkRate() {
        // 80 kg × 0.414 × 1.8 m × 0.5 kcal per kg per km.
        XCTAssertEqual(StepMath.kcalPerStep(weightKg: 80, heightCm: 180), 0.029808, accuracy: 1e-9)
        // 70 kg and 0.7 m.
        XCTAssertEqual(StepMath.kcalPerStep(weightKg: nil, heightCm: nil), 0.0245, accuracy: 1e-9)
    }

    func testOnlyEverydayStepsAboveTheBaselineCount() {
        XCTAssertEqual(StepMath.kcal(day(steps: 4999), baseline: 5000, typedKcal: 0), 0)
        XCTAssertEqual(StepMath.kcal(day(steps: 5000), baseline: 5000, typedKcal: 0), 0)
        XCTAssertEqual(StepMath.kcal(day(steps: 9000), baseline: 5000, typedKcal: 0), 100)
        XCTAssertEqual(StepMath.kcal(day(steps: 9000, everyday: 7000), baseline: 5000, typedKcal: 0), 50)
        XCTAssertEqual(StepMath.kcal(day(steps: 9000, everyday: 0), baseline: 0, typedKcal: 0), 0)
        XCTAssertEqual(StepMath.kcal(day(steps: 1000), baseline: 0, typedKcal: 0), 25)
    }

    func testTypedExerciseIsTakenOffAndNeverGoesBelowZero() {
        XCTAssertEqual(StepMath.kcal(day(steps: 9000), baseline: 5000, typedKcal: 40), 60)
        XCTAssertEqual(StepMath.kcal(day(steps: 9000), baseline: 5000, typedKcal: 350), 0)
    }

    func testTitleShowsTheGoal() {
        let locale = Locale(identifier: "en_CA")
        XCTAssertEqual(Format.stepsTitle(8412, goal: nil, locale: locale), "Steps (8,412)")
        XCTAssertEqual(Format.stepsTitle(8412, goal: 10_000, locale: locale), "Steps (8,412 of 10,000)")
    }

    func testChartValue() {
        let locale = Locale(identifier: "en_CA")
        XCTAssertEqual(Format.daySteps(8412, locale: locale), "8,412 steps")
        XCTAssertEqual(Format.daySteps(1, locale: locale), "1 step")
        XCTAssertEqual(Format.daySteps(0, locale: locale), "No steps")
        XCTAssertEqual(Format.daySteps(nil, locale: locale), "No steps")
    }

    func testTypedGoal() {
        XCTAssertEqual(ExerciseSettingsView.typedGoal("8000"), .value(8000))
        XCTAssertEqual(ExerciseSettingsView.typedGoal(" "), .none)
        for text in ["0", "100001", "many"] {
            XCTAssertEqual(
                ExerciseSettingsView.typedGoal(text), .refused("Enter a step goal from 1 to 100,000, or leave it empty."))
        }
    }

    func testNote() {
        func note(_ steps: Int, _ everyday: Int, kcal: Double = 1, typed: Bool = false) -> String {
            Format.stepsNote(
                day(steps: steps, everyday: everyday), baseline: 5000, kcal: kcal, hasTyped: typed,
                locale: Locale(identifier: "en_CA"))
        }
        XCTAssertEqual(note(3000, 3000), "Counted above 5,000.")
        XCTAssertEqual(note(8100, 5000), "3,100 in workouts. The rest count above 5,000.")
        XCTAssertEqual(note(8412, 5312), "3,100 in workouts. 312 above 5,000 counted.")
        XCTAssertEqual(note(9000, 9000, typed: true), "4,000 above 5,000 counted, less exercise you entered.")
        XCTAssertEqual(note(9000, 9000, kcal: 0, typed: true), "Covered by exercise you entered.")
    }
}
