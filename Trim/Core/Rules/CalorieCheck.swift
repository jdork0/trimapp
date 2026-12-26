import Foundation

enum CalorieWarning: Hashable, Sendable {
    /// The stated calories differ from 4P + 4C + 9F by more than 20%.
    case mismatch(stated: Double, computed: Double)
}

/// Compares stated calories with the calories the macros add up to.
enum CalorieCheck {
    /// The allowed difference, as a share of the stated calories.
    static let tolerance = 0.20

    /// A warning when every macro is known, kcal is above 0, and
    /// `|kcal − (4P + 4C + 9F)| / kcal > 0.20`. Otherwise nil.
    static func warning(for values: Nutrients) -> CalorieWarning? {
        guard values.kcal > 0,
              let protein = values.protein, let fat = values.fat, let carbs = values.carbs
        else { return nil }
        let computed = 4 * protein + 4 * carbs + 9 * fat
        guard abs(values.kcal - computed) / values.kcal > tolerance else { return nil }
        return .mismatch(stated: values.kcal, computed: computed)
    }
}
