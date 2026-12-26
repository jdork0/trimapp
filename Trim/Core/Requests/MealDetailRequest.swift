import Combine
import Foundation
import GRDB
import GRDBQuery

/// One meal item with its food as it is now.
struct MealItemDetail: Hashable, Identifiable, Sendable {
    var item: MealItem
    var food: Food
    /// The unit logging would use (`AmountMath.resolve`); nil when the item
    /// is unavailable.
    var unit: AmountUnit?
    /// The values for the item's amount at the food's current values; nil
    /// when the item is unavailable, so `AmountMath.factor` never sees a
    /// unit the food doesn't allow.
    var totals: Nutrients?
    /// The item is a recipe with no ingredients, and so unavailable.
    var isEmptyRecipe: Bool

    var id: Int64 { item.id ?? 0 }
    var isAvailable: Bool { unit != nil }
}

/// A meal or a recipe and its items in order, with the totals of the available items.
struct MealDetail: Hashable, Identifiable, Sendable {
    var meal: Meal
    var items: [MealItemDetail]
    /// The kcal of the available items only.
    var totalKcal: Double
    /// A recipe's linked food, with the values of one serving; nil for a meal.
    var recipeFood: Food?

    var id: Int64 { meal.id ?? 0 }
    /// Some item is unavailable, so `totalKcal` leaves it out.
    var isPartial: Bool { items.contains { !$0.isAvailable } }
    /// It has items and every one of them is available.
    var canLog: Bool { !items.isEmpty && !isPartial }

    static func fetch(_ db: Database, meal: Meal) throws -> MealDetail {
        var items: [MealItemDetail] = []
        for item in try AppDatabase.mealItems(db, mealID: meal.id!) {
            // The foreign key removes items with their food.
            guard let food = try Food.fetchOne(db, key: item.foodId) else { continue }
            let portions = try Portion
                .filter(Column("food_id") == item.foodId)
                .order(Column("sort_order"), Column("id"))
                .fetchAll(db)
                .map(\.value)
            let isEmptyRecipe = try Meal.isEmptyRecipe(db, foodID: item.foodId)
            let unit = isEmptyRecipe ? nil : AmountMath.resolve(
                unit: item.amountUnit, itemBasis: item.basis, foodBasis: food.basis, portions: portions)
            let totals = unit.map {
                food.nutrients.scaled(by: AmountMath.factor(unit: $0, quantity: item.quantity, basis: food.basis))
            }
            items.append(MealItemDetail(item: item, food: food, unit: unit, totals: totals, isEmptyRecipe: isEmptyRecipe))
        }
        let total = items.reduce(0) { $0 + ($1.totals?.kcal ?? 0) }
        let recipeFood = try meal.recipeFoodId.flatMap { try Food.fetchOne(db, key: $0) }
        return MealDetail(meal: meal, items: items, totalKcal: total, recipeFood: recipeFood)
    }
}

/// Observes one meal or recipe. The value is nil before the first fetch and after the
/// meal is deleted.
struct MealDetailRequest: ValueObservationQueryable {
    var mealID: Int64

    static var defaultValue: MealDetail? { nil }

    func fetch(_ db: Database) throws -> MealDetail? {
        guard let meal = try Meal.fetchOne(db, key: mealID) else { return nil }
        return try MealDetail.fetch(db, meal: meal)
    }
}
