import Foundation

/// The kinds offered in the exercise form. `other` is the freeform entry;
/// `run` and `walk` estimate active kcal from a distance and body weight.
enum ExerciseKind: CaseIterable, Sendable {
    case other, run, walk

    var title: String {
        switch self {
        case .other: "Other"
        case .run: "Run"
        case .walk: "Walk"
        }
    }

    /// Estimated active kcal per kg of body weight per km, or nil for the
    /// freeform entry.
    ///
    /// Active means above rest: the calories burned at rest over the same time
    /// are already in the daily goal. The rates are the movement parts of the
    /// ACSM equations for level ground, 0.2 mL (run) and 0.1 mL (walk) of
    /// oxygen per kg per metre, at 5 kcal per litre. The equations' other part,
    /// 3.5 mL per kg per minute, is rest and is left out. Speed cancels out, so
    /// a distance is enough. Hills aren't counted.
    var activeKcalPerKgKm: Double? {
        switch self {
        case .other: nil
        case .run: 1
        case .walk: 0.5
        }
    }
}

/// Estimated active calories for the distance-based exercises.
enum ExerciseMath {
    /// Used without a tracked weight: a typical adult's.
    static let defaultWeightKg = 70.0

    /// `weightKg × distanceKm × kind.activeKcalPerKgKm`, with
    /// `defaultWeightKg` for a nil weight. Nil for `other` or a distance ≤ 0.
    static func activeKcal(kind: ExerciseKind, distanceKm: Double, weightKg: Double?) -> Double? {
        guard let rate = kind.activeKcalPerKgKm, distanceKm > 0 else { return nil }
        return (weightKg ?? defaultWeightKg) * distanceKm * rate
    }
}
