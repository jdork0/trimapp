import Foundation

/// Estimated active calories for a day's steps.
enum StepMath {
    /// The steps a day that add nothing, unless the user changes it: the daily
    /// goal already assumes some walking. Fewer than 5,000 is the usual
    /// cut-off for a sedentary day (Tudor-Locke and Bassett, 2004).
    static let defaultBaseline = 5000

    /// Used without a height: 0.414 × 170 cm.
    static let defaultStepMetres = 0.7
    /// Step length as a part of height, a rule of thumb for walking.
    private static let stepPerHeight = 0.414

    /// The Walk rate (`ExerciseMath`) for one step.
    static func kcalPerStep(weightKg: Double?, heightCm: Double?) -> Double {
        let metres = heightCm.map { $0 / 100 * stepPerHeight } ?? defaultStepMetres
        return ExerciseMath.activeKcal(kind: .walk, distanceKm: metres / 1000, weightKg: weightKg) ?? 0
    }

    /// Whole calories for the everyday steps above `baseline`, less
    /// `typedKcal`, the day's typed-in exercise. That has no times, so any of
    /// it could be a walk or run that these steps are from. Taking all of it
    /// off means a wrong guess never raises the budget.
    static func kcal(_ day: DaySteps, baseline: Int, typedKcal: Double) -> Double {
        let counted = Double(max(0, day.everydaySteps - baseline))
        return max(0, counted * day.kcalPerStep - typedKcal).rounded()
    }
}
