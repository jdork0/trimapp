import Foundation
import GRDB

/// Every daily goal with the date it took effect (`goal_change` table). A
/// new goal applies from its date onward, so past days keep the goal they
/// had. Exercise settings aren't part of it: they apply to every day.
struct GoalHistory: Hashable, Sendable {
    /// One `goal_change` row. A nil goal means the goal was cleared from
    /// `effectiveDate`.
    struct Change: Hashable, Sendable {
        var effectiveDate: LocalDate
        var goalKcal: Double?
    }

    /// Oldest first, one per date.
    var changes: [Change]

    static let empty = GoalHistory(changes: [])

    /// The goal of the latest change on or before `date`. A date before the
    /// first change uses the first change, so a first goal also covers
    /// earlier days. Nil with no changes, or when the goal was cleared.
    func goal(on date: LocalDate) -> Double? {
        guard let first = changes.first else { return nil }
        return (changes.last { $0.effectiveDate <= date } ?? first).goalKcal
    }

    /// The latest change's goal: the one Settings shows and edits. Nil once
    /// the goal is cleared.
    var current: Double? {
        changes.last?.goalKcal
    }

    static func fetch(_ db: Database) throws -> GoalHistory {
        let rows = try Row.fetchAll(db, sql: "SELECT effective_date, goal_kcal FROM goal_change ORDER BY effective_date")
        return GoalHistory(changes: rows.compactMap { row in
            // NOT NULL in the schema; a date that isn't YYYY-MM-DD is skipped.
            guard let date = LocalDate(iso: row["effective_date"]) else { return nil }
            return Change(effectiveDate: date, goalKcal: row["goal_kcal"])
        })
    }
}
