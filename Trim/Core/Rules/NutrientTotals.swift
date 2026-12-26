import Foundation

/// The totals for the Nutrients screen: a day, one slot or, averaged, a
/// week, in the order of a Canadian Nutrition Facts table. Always
/// calculated from the entries.
struct NutrientTotals: Hashable, Sendable {
    /// One line after Calories.
    struct Row: Hashable, Sendable {
        /// Nil for fat, carbohydrate and protein, which are always shown.
        var field: NutrientField?
        var title: String
        /// "g", "mg" or "µg".
        var unit: String
        /// Unknown values added as 0.
        var total: Double
        /// Shown under Fat or Carbohydrate.
        var indented: Bool { field?.isIndented ?? false }
    }

    var kcal: Double
    var rows: [Row]

    /// Drinks add kcal and carbs, as in `DayTotals`. A quick add has 0
    /// macros and no other values.
    static func compute(entries: [LogEntry], drinks: [DrinkEntry] = []) -> NutrientTotals {
        let totals = entries.map(\.totals)

        func row(_ title: String, _ keyPath: KeyPath<Nutrients, Double?>, field: NutrientField?) -> Row {
            Row(
                field: field,
                title: title,
                unit: field?.unit ?? "g",
                total: totals.reduce(0) { $0 + ($1[keyPath: keyPath] ?? 0) })
        }
        func fieldRow(_ field: NutrientField) -> Row {
            row(field.title, field.keyPath, field: field)
        }

        var carbs = row("Carbohydrate", \.carbs, field: nil)
        carbs.total += drinks.reduce(0) { $0 + $1.carbs }
        let rows = [row("Fat", \.fat, field: nil), fieldRow(.saturatedFat), fieldRow(.transFat), carbs]
            + [fieldRow(.fibre), fieldRow(.sugars), row("Protein", \.protein, field: nil)]
            + [NutrientField.cholesterol, .sodium, .potassium, .calcium, .iron].map(fieldRow)
            + [NutrientField.vitaminA, .vitaminD, .vitaminC, .folate, .vitaminB12].map(fieldRow)
        return NutrientTotals(
            kcal: totals.reduce(0) { $0 + $1.kcal } + drinks.reduce(0) { $0 + $1.kcal },
            rows: rows)
    }

    /// Every total divided by `days`, for an average per day. Unchanged
    /// for 0 days or fewer, so it never gives NaN.
    func averaged(over days: Int) -> NutrientTotals {
        guard days > 0 else { return self }
        let count = Double(days)
        var result = self
        result.kcal /= count
        for index in result.rows.indices {
            result.rows[index].total /= count
        }
        return result
    }
}
