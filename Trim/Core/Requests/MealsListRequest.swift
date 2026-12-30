import Combine
import Foundation
import GRDB
import GRDBQuery

/// Every meal, or every recipe, whose name matches the query (all of them
/// when it is empty), sorted by name, with its items and totals. Everyday lists
/// aren't saved meals, so they are left out.
struct MealsListRequest: ValueObservationQueryable {
    var query: String
    /// Lists recipes instead of meals.
    var recipes = false

    static var defaultValue: [MealDetail] { [] }

    func fetch(_ db: Database) throws -> [MealDetail] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return try Meal.fetchAll(db)
            .filter { $0.isRecipe == recipes && $0.everydaySlot == nil && FoodRanking.matches(name: $0.name, brand: nil, query: trimmed) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { try MealDetail.fetch(db, meal: $0) }
    }
}
