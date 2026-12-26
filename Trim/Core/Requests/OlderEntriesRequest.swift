import Combine
import Foundation
import GRDB
import GRDBQuery

/// A saved food's past entries whose nutrient values differ from the food's.
struct OlderEntries: Hashable, Sendable {
    /// The food as it is now, for the "current values" column.
    var food: Food
    /// Same basis as the food, with a different `kcal`, macro or
    /// `NutrientField` value. Newest first.
    var entries: [LogEntry]
    /// Entries with a different basis. They can't be updated.
    var differentBasisCount: Int
}

/// Observes the older entries of one food. Nil before the first fetch and
/// after the food is deleted. Name, brand and serving label are not
/// compared, so a rename alone lists nothing.
struct OlderEntriesRequest: ValueObservationQueryable {
    var foodID: Int64

    static var defaultValue: OlderEntries? { nil }

    func fetch(_ db: Database) throws -> OlderEntries? {
        guard let food = try Food.fetchOne(db, key: foodID) else { return nil }
        // `IS NOT` treats NULL on one side and a value on the other as different.
        let fields = NutrientField.allCases
        let fieldsDiffer = fields.map { " OR \($0.rawValue) IS NOT ?" }.joined()
        let baseValues: [(any DatabaseValueConvertible)?] = [
            foodID, food.basis.rawValue, food.kcal, food.protein, food.fat, food.carbs,
        ]
        let fieldValues: [(any DatabaseValueConvertible)?] = fields.map { food.nutrients[keyPath: $0.keyPath] }
        let entries = try LogEntry.fetchAll(
            db,
            sql: """
                SELECT * FROM log_entry
                WHERE food_id = ? AND basis = ?
                  AND (kcal IS NOT ? OR protein IS NOT ? OR fat IS NOT ? OR carbs IS NOT ?\(fieldsDiffer))
                ORDER BY date DESC, created_at DESC, id DESC
                """,
            arguments: StatementArguments(baseValues + fieldValues))
        let differentBasisCount = try LogEntry
            .filter(Column("food_id") == foodID && Column("basis") != food.basis.rawValue)
            .fetchCount(db)
        return OlderEntries(food: food, entries: entries, differentBasisCount: differentBasisCount)
    }
}
