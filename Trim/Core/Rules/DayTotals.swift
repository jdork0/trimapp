import Foundation

/// The totals for one day, always calculated from the entries, never stored.
struct DayTotals: Hashable, Sendable {
    var foodKcal: Double
    /// Macros in g. An unknown value adds 0.
    var protein: Double
    var fat: Double
    var carbs: Double
    /// Of two overlapping synced workouts, only the one that counts
    /// (`WorkoutOverlap`). Includes `stepKcal`.
    var exerciseKcal: Double
    /// The part of `exerciseKcal` from steps (`StepMath`).
    var stepKcal: Double = 0
    /// Canadian standard drinks.
    var standardDrinks: Double = 0

    static let empty = DayTotals(foodKcal: 0, protein: 0, fat: 0, carbs: 0, exerciseKcal: 0)

    /// An unknown macro adds 0. Quick adds store 0 macros. Drinks add to
    /// food kcal and carbs; their protein and fat count as 0.
    static func compute(
        entries: [LogEntry], exercise: [ExerciseEntry], drinks: [DrinkEntry] = [],
        steps: DaySteps? = nil, stepBaseline: Int = StepMath.defaultBaseline
    ) -> DayTotals {
        var totals = DayTotals.empty
        for entry in entries {
            let values = entry.totals
            totals.foodKcal += values.kcal
            totals.protein += values.protein ?? 0
            totals.fat += values.fat ?? 0
            totals.carbs += values.carbs ?? 0
        }
        for drink in drinks {
            totals.foodKcal += drink.kcal
            totals.carbs += drink.carbs
            totals.standardDrinks += drink.standardDrinks
        }
        let uncounted = WorkoutOverlap.uncounted(exercise)
        totals.exerciseKcal = exercise.reduce(0) { sum, entry in
            entry.healthUuid.map { uncounted[$0] != nil } == true ? sum : sum + entry.kcal
        }
        if let steps {
            let typed = exercise.filter { !$0.isSynced }.reduce(0) { $0 + $1.kcal }
            totals.stepKcal = StepMath.kcal(steps, baseline: stepBaseline, typedKcal: typed)
            totals.exerciseKcal += totals.stepKcal
        }
        return totals
    }

    /// Food − exercise, whatever the exercise setting is. Negative when more
    /// was burned than eaten. With exercise off the requests pass in no
    /// exercise, so this equals food.
    var netKcal: Double { foodKcal - exerciseKcal }

    /// The exercise kcal that add to the budget: 0 unless exercise adds to
    /// it, otherwise `min(exercise × percent / 100, maxKcal)`. A nil
    /// percent counts all of it and a nil maximum doesn't limit it.
    func countedExercise(mode: ExerciseMode, percent: Double? = nil, maxKcal: Double? = nil) -> Double {
        guard mode == .addsToBudget else { return 0 }
        // No percentage counts `exerciseKcal` itself: `× 100 / 100` can come
        // back a little lower (0.1 + 1.3 does).
        let share = percent.map { exerciseKcal * $0 / 100 } ?? exerciseKcal
        return maxKcal.map { min(share, $0) } ?? share
    }

    /// `goal + counted exercise − food`, or nil with no goal.
    func remaining(goal: Double?, mode: ExerciseMode, percent: Double? = nil, maxKcal: Double? = nil) -> Double? {
        guard let goal else { return nil }
        return goal + countedExercise(mode: mode, percent: percent, maxKcal: maxKcal) - foodKcal
    }
}
