import Foundation
import GRDB

// Sharing a food, meal or recipe, and adding one that was shared.
extension AppDatabase {
    // MARK: Making

    func sharedItem(foodID: Int64) throws -> SharedItem {
        try reader.read { db in
            guard let food = try Food.fetchOne(db, key: foodID) else { throw AppDatabaseError.notFound }
            return .food(try Self.sharedFood(db, food))
        }
    }

    /// A meal with its foods and recipes, or a recipe with its ingredients.
    /// Throws `unavailable` when an amount no longer fits its food, also inside
    /// a meal's recipe, where the meal itself can still be logged.
    func sharedItem(mealID: Int64) throws -> SharedItem {
        try reader.read { db in
            guard let meal = try Meal.fetchOne(db, key: mealID) else { throw AppDatabaseError.notFound }
            return .group(try Self.sharedGroup(db, meal))
        }
    }

    private static func sharedFood(_ db: Database, _ food: Food) throws -> SharedFood {
        SharedFood(
            name: food.name, brand: food.brand, source: food.source, barcode: food.barcode, cnfID: food.cnfId,
            basis: food.basis, servingLabel: food.servingLabel, nutrients: food.nutrients,
            portions: try portionValues(db, foodID: food.id!))
    }

    private static func sharedGroup(_ db: Database, _ meal: Meal) throws -> SharedGroup {
        let items = try MealDetail.fetch(db, meal: meal).items.map { detail in
            let recipe = try Meal.filter(Column("recipe_food_id") == detail.food.id).fetchOne(db)
            if let recipe, detail.isEmptyRecipe { throw SharedItemError.empty(name: recipe.name) }
            guard let unit = detail.unit else {
                throw SharedItemError.unavailable(name: detail.food.name, group: meal.name)
            }
            var portion: String?
            if case .portion(let label, _) = unit { portion = label }
            return SharedEntry(
                item: try recipe.map { .group(try sharedGroup(db, $0)) } ?? .food(try sharedFood(db, detail.food)),
                quantity: detail.item.quantity, unit: unit.code, portion: portion)
        }
        return SharedGroup(name: meal.name, servings: meal.servings, items: items)
    }

    // MARK: Adding

    /// True when a saved meal, or a saved recipe, already has this name.
    func hasGroup(named name: String, isRecipe: Bool) throws -> Bool {
        try reader.read { db in
            try !Meal
                .filter(sql: "name = ? COLLATE NOCASE AND (recipe_food_id IS NOT NULL) = ? AND everyday_slot IS NULL", arguments: [name.trimmed, isRecipe])
                .isEmpty(db)
        }
    }

    /// Adds a shared item, or nothing when any part of it fails.
    ///
    /// A food that is already saved with the same values is used as it is, and
    /// no saved food's values are changed. A meal or recipe is always added as
    /// a new one, but a recipe that a meal has twice is added once. A shared
    /// food is listed in the Foods tab; the foods of a meal or recipe that are
    /// new go to "Logged foods".
    func add(_ item: SharedItem) throws {
        try writer.write { db in
            var recipes: [SharedGroup: Meal] = [:]
            switch item {
            case .food(let food):
                var saved = try Self.addFood(db, food)
                if !saved.listed {
                    saved.listed = true
                    try saved.update(db)
                }
            case .group(let group):
                try Self.addGroup(db, group, recipes: &recipes)
            }
        }
    }

    @discardableResult
    private static func addGroup(
        _ db: Database, _ group: SharedGroup, recipes: inout [SharedGroup: Meal]
    ) throws -> Meal {
        if let added = recipes[group] { return added }
        let name = group.name.trimmed
        var meal: Meal
        if let servings = group.servings {
            meal = try insertRecipe(db, name: name, servings: servings)
        } else {
            let now = Date().timeIntervalSince1970
            meal = Meal(name: name, createdAt: now, updatedAt: now)
            try meal.insert(db)
        }
        for (index, entry) in group.items.enumerated() {
            let foodID: Int64
            let basis: Basis
            switch entry.item {
            case .food(let shared):
                foodID = try addFood(db, shared).id!
                basis = shared.basis
            case .group(let recipe):
                foodID = try addGroup(db, recipe, recipes: &recipes).recipeFoodId!
                basis = .serving
            }
            // `SharedItem` checks its units when it is read.
            guard let unit = entry.amountUnit else { throw AppDatabaseError.unitNotAllowed }
            var item = MealItem(
                mealId: meal.id!, foodId: foodID, quantity: entry.quantity, unitCode: unit.code,
                basis: basis, sortOrder: index)
            item.amountUnit = unit
            try item.insert(db)
        }
        try refreshRecipe(db, mealID: meal.id!)
        if group.isRecipe { recipes[group] = meal }
        return meal
    }

    /// The saved food that is the same as `shared`, or a new one. A new one
    /// leaves out a barcode or CNF code that another saved food has, because
    /// only one food can have each.
    private static func addFood(_ db: Database, _ shared: SharedFood) throws -> Food {
        let isServing = shared.basis == .serving
        let servingLabel = isServing ? shared.servingLabel : nil
        let portions = isServing ? [] : shared.portions
        let name = shared.name.trimmed

        // The ones with the same code first, then the oldest.
        let candidates = try Food.fetchAll(
            db,
            sql: """
                SELECT * FROM food
                WHERE (barcode = :barcode OR cnf_id = :cnf
                       OR (name = :name COLLATE NOCASE AND brand IS :brand COLLATE NOCASE))
                  AND id NOT IN (SELECT recipe_food_id FROM meal WHERE recipe_food_id IS NOT NULL)
                ORDER BY barcode IS :barcode DESC, cnf_id IS :cnf DESC, id
                """,
            arguments: ["barcode": shared.barcode, "cnf": shared.cnfID, "name": name, "brand": shared.brand])
        for food in candidates
        where food.basis == shared.basis && food.servingLabel == servingLabel && food.nutrients == shared.nutrients {
            if try portionValues(db, foodID: food.id!) == portions { return food }
        }

        let now = Date().timeIntervalSince1970
        var food = Food(
            id: nil, name: name, brand: shared.brand, source: shared.source,
            barcode: candidates.contains { $0.barcode == shared.barcode } ? nil : shared.barcode,
            cnfId: candidates.contains { $0.cnfId == shared.cnfID } ? nil : shared.cnfID,
            basis: shared.basis, servingLabel: servingLabel, kcal: 0, createdAt: now, updatedAt: now)
        food.nutrients = shared.nutrients
        try food.insert(db)
        for (index, value) in portions.enumerated() {
            var portion = Portion(foodId: food.id!, label: value.label, amount: value.amount, sortOrder: index)
            try portion.insert(db)
        }
        return food
    }

    private static func portionValues(_ db: Database, foodID: Int64) throws -> [PortionValue] {
        try Portion.filter(Column("food_id") == foodID).order(Column("sort_order"), Column("id"))
            .fetchAll(db).map(\.value)
    }
}
