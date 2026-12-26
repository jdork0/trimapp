import Foundation
import GRDB

/// The share of the daily calorie goal for each macro, in whole percentages
/// that add up to 100.
struct MacroGoals: Hashable, Sendable {
    var protein: Int
    var fat: Int
    var carbs: Int

    /// What turning macro goals on starts from. Inside Health Canada's ranges
    /// for adults.
    static let starting = MacroGoals(protein: 20, fat: 30, carbs: 50)

    /// Checked by `setMacroGoals` and by the table itself.
    var isValid: Bool {
        [protein, fat, carbs].allSatisfy((0...100).contains) && protein + fat + carbs == 100
    }

    /// The grams of each macro in `kcal`, at 4 kcal a gram for protein and
    /// carbs and 9 for fat.
    func grams(forKcal kcal: Double) -> MacroGrams {
        MacroGrams(
            protein: kcal * Double(protein) / 100 / 4,
            fat: kcal * Double(fat) / 100 / 9,
            carbs: kcal * Double(carbs) / 100 / 4)
    }
}

/// A day's macro targets in g.
struct MacroGrams: Hashable, Sendable {
    var protein: Double
    var fat: Double
    var carbs: Double
}

/// Every macro split with the date it took effect (`macro_goal_change` table).
/// Follows the same date rule as `GoalHistory`.
struct MacroGoalHistory: Hashable, Sendable {
    /// One row. Nil goals mean they were turned off from `effectiveDate`.
    struct Change: Hashable, Sendable {
        var effectiveDate: LocalDate
        var goals: MacroGoals?
    }

    /// Oldest first, one per date.
    var changes: [Change]

    /// The split of the latest change on or before `date`. A date before the
    /// first change uses the first change.
    func goals(on date: LocalDate) -> MacroGoals? {
        guard let first = changes.first else { return nil }
        return (changes.last { $0.effectiveDate <= date } ?? first).goals
    }

    /// The split Settings shows and edits. Nil while macro goals are off.
    var current: MacroGoals? {
        changes.last?.goals
    }

    static func fetch(_ db: Database) throws -> MacroGoalHistory {
        let rows = try Row.fetchAll(
            db, sql: "SELECT effective_date, protein, fat, carbs FROM macro_goal_change ORDER BY effective_date")
        return MacroGoalHistory(changes: rows.compactMap { row in
            // A date that isn't YYYY-MM-DD is skipped, as in `GoalHistory`.
            guard let date = LocalDate(iso: row["effective_date"]) else { return nil }
            // The table allows all three or none.
            let protein: Int? = row["protein"], fat: Int? = row["fat"], carbs: Int? = row["carbs"]
            guard let protein, let fat, let carbs else { return Change(effectiveDate: date, goals: nil) }
            return Change(effectiveDate: date, goals: MacroGoals(protein: protein, fat: fat, carbs: carbs))
        })
    }
}
