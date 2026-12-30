import Foundation
import GRDB

/// A saved meal: a named group of saved foods, each with an amount, that is
/// logged in one step (`meal` table).
///
/// A recipe is stored the same way, with a number of servings and a linked
/// food that holds the values of one serving. It is logged as that food, so
/// it becomes one entry. `AppDatabase` keeps the food's values up to date.
///
/// So is a slot's everyday list, which isn't shown among the saved meals
/// (`AppDatabase.addEverydayMeals`).
struct Meal: Codable, Hashable, Identifiable, Sendable {
    var id: Int64?
    var name: String
    /// Unix seconds.
    var createdAt: Double
    var updatedAt: Double
    /// The linked food, per 1 serving. Set only for recipes.
    var recipeFoodId: Int64?
    /// Set only for recipes.
    var servings: Double?
    /// The slot this is the everyday list of. Nil for a saved meal or recipe.
    var everydaySlot: Slot? = nil
    /// Also adds an everyday list to days Trim wasn't opened.
    var fillsMissedDays = false

    var isRecipe: Bool { recipeFoodId != nil }
}

extension Meal: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "meal"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    static let items = hasMany(MealItem.self)

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    /// True for the linked food of a recipe with no ingredients. Its values
    /// are out of date, so a meal that contains it can't be logged.
    static func isEmptyRecipe(_ db: Database, foodID: Int64) throws -> Bool {
        try Bool.fetchOne(db, sql: """
            SELECT EXISTS (
                SELECT 1 FROM meal
                WHERE recipe_food_id = ? AND id NOT IN (SELECT meal_id FROM meal_item))
            """, arguments: [foodID]) ?? false
    }

    /// The linked foods of every recipe, or only of those with no ingredients.
    static func recipeFoodIDs(_ db: Database, onlyWithoutItems: Bool = false) throws -> Set<Int64> {
        try Int64.fetchSet(db, sql: """
            SELECT recipe_food_id FROM meal
            WHERE recipe_food_id IS NOT NULL
            """ + (onlyWithoutItems ? " AND id NOT IN (SELECT meal_id FROM meal_item)" : ""))
    }
}

/// One food in a meal or a recipe, with its amount (`meal_item` table). It links to the
/// saved food, so logging uses the food's current values. `basis` is the
/// food's basis when the amount was chosen; when the food's basis differs
/// later, the item is unavailable (`AmountMath.resolve`).
struct MealItem: Codable, Hashable, Identifiable, Sendable {
    var id: Int64?
    var mealId: Int64
    var foodId: Int64
    var quantity: Double
    /// The `unit` column: `base`, `portion` or `serving`.
    var unitCode: String
    var portionLabel: String?
    var portionAmount: Double?
    var basis: Basis
    var sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case id, mealId, foodId, quantity, portionLabel, portionAmount, basis, sortOrder
        case unitCode = "unit"
    }

    /// The unit as stored. A portion's amount is the one saved with the
    /// item; `AmountMath.resolve` gives the one to use now.
    var amountUnit: AmountUnit {
        get {
            switch unitCode {
            case "portion":
                .portion(label: portionLabel ?? "", amount: portionAmount ?? 0)
            case "serving":
                .serving
            default:
                .base
            }
        }
        set {
            unitCode = newValue.code
            if case .portion(let label, let amount) = newValue {
                portionLabel = label
                portionAmount = amount
            } else {
                portionLabel = nil
                portionAmount = nil
            }
        }
    }
}

extension MealItem: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "meal_item"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    static let meal = belongsTo(Meal.self)
    static let food = belongsTo(Food.self)

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
