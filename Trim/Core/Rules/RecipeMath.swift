import Foundation

/// The values of one serving of a recipe.
enum RecipeMath {
    /// The sum of the ingredients' totals, divided by `servings`. An unknown
    /// value adds 0; a value is unknown only when no ingredient has it.
    static func perServing(ingredients: [Nutrients], servings: Double) -> Nutrients {
        precondition(servings > 0, "A recipe must have more than 0 servings")
        var total = Nutrients(kcal: ingredients.reduce(0) { $0 + $1.kcal }, protein: nil, fat: nil, carbs: nil)
        for keyPath in Nutrients.optionalKeyPaths {
            let known = ingredients.compactMap { $0[keyPath: keyPath] }
            total[keyPath: keyPath] = known.isEmpty ? nil : known.reduce(0, +)
        }
        return total.scaled(by: 1 / servings)
    }
}
