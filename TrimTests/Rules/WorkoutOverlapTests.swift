import XCTest
@testable import Trim

final class WorkoutOverlapTests: XCTestCase {
    /// A synced entry from `start` to `end`, in minutes.
    private func entry(
        _ id: String, _ source: String, _ start: Double, _ end: Double, kcal: Double, preferred: Bool = false
    ) -> ExerciseEntry {
        ExerciseEntry(
            date: LocalDate(year: 2026, month: 12, day: 8), description: "Workout", kcal: kcal, createdAt: start * 60,
            healthUuid: id, sourceId: source, sourceName: source, startAt: start * 60, endAt: end * 60,
            preferred: preferred)
    }

    func testOverlappingWorkoutsCountTheOneWithFewerCalories() {
        let fitness = entry("F", "Fitness", 0, 30, kcal: 210)
        let garmin = entry("G", "Garmin", -2, 33, kcal: 260)
        XCTAssertEqual(WorkoutOverlap.uncounted([fitness, garmin]), ["G": "Fitness"])
        XCTAssertEqual(WorkoutOverlap.uncounted([garmin, fitness]), ["G": "Fitness"], "any order")
        XCTAssertEqual(DayTotals.compute(entries: [], exercise: [fitness, garmin]).exerciseKcal, 210)
    }

    func testHalfOfTheShorterWorkoutIsEnough() {
        let long = entry("L", "A", 0, 60, kcal: 100)
        XCTAssertEqual(WorkoutOverlap.uncounted([long, entry("S", "B", 50, 70, kcal: 200)]), ["S": "A"], "exactly half")
        XCTAssertEqual(WorkoutOverlap.uncounted([long, entry("S", "B", 51, 71, kcal: 200)]), [:], "under half")
        XCTAssertEqual(WorkoutOverlap.uncounted([long, entry("S", "B", 60, 80, kcal: 200)]), [:], "only touching")
        XCTAssertEqual(WorkoutOverlap.uncounted([long, entry("S", "B", 30, 30, kcal: 200)]), [:], "no length")
    }

    func testSameAppIsNeverPaired() {
        XCTAssertEqual(
            WorkoutOverlap.uncounted([entry("1", "A", 0, 30, kcal: 100), entry("2", "A", 0, 30, kcal: 200)]), [:])
    }

    func testNoCaloriesLosesToAnyCalories() {
        let none = entry("N", "A", 0, 30, kcal: 0)
        XCTAssertEqual(WorkoutOverlap.uncounted([none, entry("S", "B", 0, 30, kcal: 300)]), ["N": "B"])
    }

    func testTheUsersChoiceWins() {
        let chosen = entry("G", "Garmin", 0, 30, kcal: 260, preferred: true)
        XCTAssertEqual(WorkoutOverlap.uncounted([entry("F", "Fitness", 0, 30, kcal: 210), chosen]), ["F": "Garmin"])
        XCTAssertEqual(
            WorkoutOverlap.uncounted([
                entry("F", "Fitness", 0, 30, kcal: 210), entry("Z", "Garmin", 0, 30, kcal: 0, preferred: true),
            ]), ["F": "Garmin"], "even with no calories")
    }

    /// B overlaps A and C, which don't overlap each other.
    func testThreeWorkouts() {
        let a = entry("A", "A", 0, 30, kcal: 200)
        let c = entry("C", "C", 30, 60, kcal: 300)
        XCTAssertEqual(WorkoutOverlap.uncounted([a, entry("B", "B", 15, 45, kcal: 100), c]), ["A": "B", "C": "B"])
        XCTAssertEqual(WorkoutOverlap.uncounted([a, entry("B", "B", 15, 45, kcal: 400), c]), ["B": "A"])
    }

    func testTypedInExerciseAlwaysCounts() {
        let typed = ExerciseEntry(
            date: LocalDate(year: 2026, month: 12, day: 8), description: "Run", kcal: 300, createdAt: 0)
        let synced = entry("F", "Fitness", 0, 30, kcal: 210)
        XCTAssertEqual(WorkoutOverlap.uncounted([typed, typed, synced]), [:])
        XCTAssertEqual(DayTotals.compute(entries: [], exercise: [typed, typed, synced]).exerciseKcal, 810)
    }
}
