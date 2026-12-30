import Foundation
import GRDB

enum AppDatabaseError: Error, LocalizedError, Equatable {
    /// The barcode or CNF food already belongs to another saved food.
    case duplicate(existingID: Int64)
    case notFound
    /// The unit isn't one of the units allowed for this food or entry.
    case unitNotAllowed
    case quantityNotPositive
    case goalNotPositive
    /// Macro goals aren't whole percentages that add up to 100.
    case macroGoalsInvalid
    /// The exercise percentage isn't a whole number from 1 to 99.
    case exercisePercentOutOfRange
    /// The exercise maximum is 0 or below, or not finite.
    case exerciseMaxNotPositive
    /// The step baseline isn't a whole number from 0 to 100,000.
    case stepBaselineOutOfRange
    /// The step goal isn't a whole number from 1 to 100,000.
    case stepGoalOutOfRange
    /// `updateQuickAdd` was called on a food entry.
    case notQuickAdd
    /// The entry's saved food was deleted.
    case foodDeleted
    /// The entry and its saved food have different bases.
    case basisDiffers
    case sameSlot
    /// The database was written by a newer version of the app.
    case newerVersion
    case nameEmpty
    /// `logMeal` was called on a meal with no items.
    case mealEmpty
    /// A meal item's unit no longer fits its food (`AmountMath.resolve`).
    case mealItemUnavailable(name: String)
    /// "Save as meal" found no entry it could save.
    case nothingToSave
    /// A drink's ABV is below 0 or 100 and above.
    case abvOutOfRange
    /// A drink's count is below 1.
    case countNotPositive
    /// A drink's sub-type isn't in this build's catalog, or belongs to
    /// another type.
    case drinkSubtypeUnknown
    /// A custom drink's calories are missing, below 0 or not finite.
    case drinkKcalInvalid
    /// A recipe's servings are 0, below 0 or not finite.
    case servingsNotPositive
    /// A recipe was added to another recipe.
    case recipeInRecipe(name: String)
    /// A meal item is a recipe with no ingredients.
    case recipeEmpty(name: String)
    /// `deleteFood` was called on an ingredient of these recipes.
    case usedInRecipes(names: [String])
    /// Another meal slot, visible or hidden, already has this name.
    case slotNameTaken(name: String, hidden: Bool)
    /// Removing this slot would leave no visible slot.
    case lastVisibleSlot
    /// `reorderSlots` was given a list that isn't the current visible slots.
    case slotsChanged
    /// `deleteRemovedSlot` was called on a visible slot.
    case slotNotRemoved
    /// A weight is outside `WeightKind.limits`.
    case weightOutOfRange
    /// A body fat % is outside `WeightKind.limits`.
    case bodyFatOutOfRange
    /// A height is outside `AppSettings.isValidHeight`.
    case heightOutOfRange
    /// A birth year is before 1900 or after this year.
    case birthYearOutOfRange
    /// A typed weigh-in's time is after now.
    case readingInFuture
    /// Another typed weigh-in has the same minute.
    case readingTimeTaken
    /// `updateWeighIn` was called on a weigh-in from Apple Health.
    case readingFromHealth

    var errorDescription: String? {
        switch self {
        case .duplicate: "This food is already saved."
        case .notFound: "The item no longer exists."
        case .unitNotAllowed: "That unit can't be used for this food."
        case .quantityNotPositive: "Enter an amount above 0."
        case .goalNotPositive: "Enter a goal above 0."
        case .macroGoalsInvalid: "Enter whole percentages that add up to 100."
        case .exercisePercentOutOfRange: "Enter a whole percentage from 1 to 99."
        case .exerciseMaxNotPositive: "Enter a maximum above 0."
        case .stepBaselineOutOfRange: "Enter a whole number of steps from 0 to 100,000."
        case .stepGoalOutOfRange: "Enter a step goal from 1 to 100,000, or leave it empty."
        case .notQuickAdd: "Only a quick add can be edited this way."
        case .foodDeleted: "The saved food was deleted."
        case .basisDiffers: "The saved food's values are now measured differently."
        case .sameSlot: "Choose a different day or meal to copy from."
        case .newerVersion: "This data was saved by a newer version of Trim. Install the newer build."
        case .nameEmpty: "Enter a name."
        case .mealEmpty: "This meal has no items."
        case .mealItemUnavailable(let name): "\(name)'s amount no longer fits the saved food. Edit it in the meal or recipe first."
        case .nothingToSave: "Nothing here can be saved as a meal: quick adds, drinks, deleted foods, recipes with no ingredients, and amounts the food no longer has can't be in a meal."
        case .abvOutOfRange: "Enter an alcohol % from 0 to below 100."
        case .countNotPositive: "Enter a count of 1 or more."
        case .drinkSubtypeUnknown: "Choose a kind of drink from the list."
        case .drinkKcalInvalid: "Enter the calories in one drink, 0 or more."
        case .servingsNotPositive: "Enter a number of servings above 0."
        case .recipeInRecipe(let name): "\(name) is a recipe, and a recipe can't be an ingredient of another one."
        case .recipeEmpty(let name): "\(name) is a recipe with no ingredients. Add some to it first, in Foods → Recipes."
        case .usedInRecipes(let names):
            "This food is an ingredient of \(names.formatted(.list(type: .and))). Remove it there first."
        case .slotNameTaken(let name, let hidden):
            hidden
                ? "A removed meal slot is called \(name). Add a slot with that name to bring it back."
                : "There's already a meal slot called \(name)."
        case .lastVisibleSlot: "Keep at least one meal slot."
        case .slotsChanged: "The meal slots changed. Try again."
        case .slotNotRemoved: "Remove the meal slot before deleting it."
        case .weightOutOfRange: "Enter a weight from 20 to 350 kg."
        case .bodyFatOutOfRange: "Enter a body fat % from 1 to 75."
        case .heightOutOfRange: "Enter a height from 100 to 250 cm."
        case .birthYearOutOfRange: "Enter a birth year from \(String(AppSettings.firstBirthYear)) to this year."
        case .readingInFuture: "Choose a time that isn't in the future."
        case .readingTimeTaken: "You already added a reading at this time. Edit that one instead."
        case .readingFromHealth: "Readings from Apple Health can't be edited in Trim."
        }
    }
}

extension URL {
    /// `Application Support/Trim`, which holds `personal.sqlite` and the
    /// undo snapshot.
    static var personalDataFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Trim", directoryHint: .isDirectory)
    }
}

/// The personal database. Every write is one transaction, run synchronously
/// on the caller's thread.
final class AppDatabase: Sendable {
    let writer: any DatabaseWriter

    /// Read-only access for screens and requests.
    var reader: any DatabaseReader { writer }

    private init(writer: any DatabaseWriter) throws {
        self.writer = writer
        let migrator = Migrations.migrator
        if try writer.read({ try migrator.hasBeenSuperseded($0) }) {
            throw AppDatabaseError.newerVersion
        }
        try migrator.migrate(writer)
    }

    /// Creates the folder if needed, opens `personal.sqlite` and migrates it.
    /// It never deletes or recreates an existing file.
    static func openPersonal(directory: URL = .personalDataFolder) throws -> AppDatabase {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = personalFile(in: directory).path(percentEncoded: false)
        return try AppDatabase(writer: DatabasePool(path: path))
    }

    static func personalFile(in directory: URL) -> URL {
        directory.appending(path: "personal.sqlite")
    }

    /// An empty, migrated database in memory, for tests and previews.
    static func inMemory() throws -> AppDatabase {
        try AppDatabase(writer: DatabaseQueue())
    }

    static var now: Double { Date().timeIntervalSince1970 }

    // MARK: Foods

    /// Inserts a new food (`id == nil`) or updates one, and replaces its
    /// portions. The recipes that use the food take its new values.
    /// `listed` applies only to a new food: an update keeps the stored value.
    @discardableResult
    func saveFood(_ draft: FoodDraft, id: Int64?, listed: Bool = false) throws -> Food {
        try writer.write { db in
            if let barcode = draft.barcode,
               let other = try Food.filter(Column("barcode") == barcode).fetchOne(db),
               other.id != id {
                throw AppDatabaseError.duplicate(existingID: other.id!)
            }
            if let cnfID = draft.cnfID,
               let other = try Food.filter(Column("cnf_id") == cnfID).fetchOne(db),
               other.id != id {
                throw AppDatabaseError.duplicate(existingID: other.id!)
            }

            let now = Self.now
            var food: Food
            if let id {
                guard let existing = try Food.fetchOne(db, key: id) else { throw AppDatabaseError.notFound }
                food = existing
            } else {
                food = Food(
                    id: nil, name: "", source: draft.source, basis: draft.basis, kcal: 0,
                    createdAt: now, updatedAt: now, listed: listed)
            }
            food.name = draft.name
            food.brand = draft.brand
            food.source = draft.source
            food.barcode = draft.barcode
            food.cnfId = draft.cnfID
            food.basis = draft.basis
            food.servingLabel = draft.basis == .serving ? draft.servingLabel : nil
            food.nutrients = draft.per100OrServing
            food.updatedAt = now
            try food.save(db)

            let foodID = food.id!
            try Portion.filter(Column("food_id") == foodID).deleteAll(db)
            if draft.basis != .serving {
                for (index, value) in draft.portions.enumerated() {
                    var portion = Portion(
                        foodId: foodID, label: value.label, amount: value.amount, sortOrder: index)
                    try portion.insert(db)
                }
            }
            for recipe in try Self.recipes(db, usingFoodID: foodID) {
                try Self.refreshRecipe(db, mealID: recipe.id!)
            }
            return food
        }
    }

    /// Past entries keep their copies; their `food_id` becomes NULL. Throws
    /// `usedInRecipes` for an ingredient, because removing it would make the
    /// recipe's calories too low.
    func deleteFood(id: Int64) throws {
        try writer.write { db in
            let recipes = try Self.recipes(db, usingFoodID: id)
            guard recipes.isEmpty else { throw AppDatabaseError.usedInRecipes(names: recipes.map(\.name)) }
            try Food.deleteOne(db, key: id)
            // It may have been the last everyday food of a removed slot.
            try Self.deleteEmptyHiddenSlots(db)
        }
    }

    /// Lists the food in the Foods tab, or moves it to "Logged foods".
    /// Not an edit of the food, so `updated_at` stays.
    func setFoodListed(id: Int64, listed: Bool) throws {
        try writer.write { db in
            try db.execute(sql: "UPDATE food SET listed = ? WHERE id = ?", arguments: [listed, id])
            guard db.changesCount == 1 else { throw AppDatabaseError.notFound }
        }
    }

    /// The names of the recipes a food is an ingredient of.
    func recipeNames(usingFoodID foodID: Int64) throws -> [String] {
        try reader.read { db in try Self.recipes(db, usingFoodID: foodID).map(\.name) }
    }

    func food(barcode: String) throws -> Food? {
        try reader.read { db in try Food.filter(Column("barcode") == barcode).fetchOne(db) }
    }

    func food(cnfID: Int) throws -> Food? {
        try reader.read { db in try Food.filter(Column("cnf_id") == cnfID).fetchOne(db) }
    }

    /// The oldest saved food with this name and brand, ignoring ASCII case:
    /// how a restaurant item is recognized as already saved.
    func food(name: String, brand: String) throws -> Food? {
        try reader.read { db in
            try Food
                .filter(sql: "name = ? COLLATE NOCASE AND brand = ? COLLATE NOCASE", arguments: [name, brand])
                .order(Column("id"))
                .fetchOne(db)
        }
    }

    func portions(foodID: Int64) throws -> [Portion] {
        try reader.read { db in try Self.portions(db, foodID: foodID) }
    }

    /// The amount of the newest entry for this food.
    func lastUse(foodID: Int64) throws -> (quantity: Double, unit: AmountUnit)? {
        try reader.read { db in
            try LogEntry
                .filter(Column("food_id") == foodID)
                .order(Column("created_at").desc, Column("id").desc)
                .fetchOne(db)
                .map { ($0.quantity, $0.amountUnit) }
        }
    }

    // MARK: Log entries

    /// Logs a saved food, copying every value from it.
    @discardableResult
    func logFood(foodID: Int64, date: LocalDate, slot: Slot, quantity: Double, unit: AmountUnit) throws -> LogEntry {
        guard quantity > 0 else { throw AppDatabaseError.quantityNotPositive }
        return try writer.write { db in
            guard let food = try Food.fetchOne(db, key: foodID) else { throw AppDatabaseError.notFound }
            let portions = try Self.portions(db, foodID: foodID).map(\.value)
            guard AmountMath.availableUnits(basis: food.basis, portions: portions).contains(unit) else {
                throw AppDatabaseError.unitNotAllowed
            }
            var entry = Self.foodEntry(
                food, date: date, slot: slot, createdAt: Self.now, quantity: quantity, unit: unit)
            try entry.insert(db)
            return entry
        }
    }

    /// One entry, for editing it. Throws `notFound` when it was deleted.
    func entry(id: Int64) throws -> LogEntry {
        try reader.read { db in try Self.entry(db, id: id) }
    }

    @discardableResult
    func quickAdd(kcal: Double, date: LocalDate, slot: Slot) throws -> LogEntry {
        try writer.write { db in
            var entry = LogEntry(
                date: date, slot: slot, createdAt: Self.now, kind: .quick, foodId: nil,
                name: "Quick add", brand: nil, source: nil, barcode: nil, cnfId: nil,
                basis: .serving, servingLabel: nil, kcal: kcal, protein: 0, fat: 0, carbs: 0,
                quantity: 1, unitCode: AmountUnit.serving.code)
            try entry.insert(db)
            return entry
        }
    }

    /// Changes only `kcal`, and `slot` when given, and only on a quick add.
    func updateQuickAdd(id: Int64, kcal: Double, slot: Slot? = nil) throws {
        try writer.write { db in
            var entry = try Self.entry(db, id: id)
            guard entry.kind == .quick else { throw AppDatabaseError.notQuickAdd }
            entry.kcal = kcal
            if let slot { entry.slot = slot }
            try entry.update(db)
            if slot != nil { try Self.deleteEmptyHiddenSlots(db) }
        }
    }

    /// The past entries of a saved food that use older values and can be
    /// updated, as `OlderEntriesRequest` lists them. Newest first.
    func olderEntryIDs(foodID: Int64) throws -> [Int64] {
        try reader.read { db in
            try OlderEntriesRequest(foodID: foodID).fetch(db)?.entries.compactMap(\.id) ?? []
        }
    }

    /// Re-copies the saved food's current name, brand and values into one
    /// entry, keeping its amount, day and slot.
    func applyCurrentFoodValues(entryID: Int64) throws {
        try applyCurrentFoodValues(entryIDs: [entryID])
    }

    /// The same as `applyCurrentFoodValues(entryID:)` for every ID, in one
    /// transaction: if any entry fails, none changes.
    func applyCurrentFoodValues(entryIDs: [Int64]) throws {
        try writer.write { db in
            for id in entryIDs {
                var entry = try Self.entry(db, id: id)
                guard let foodID = entry.foodId, let food = try Food.fetchOne(db, key: foodID) else {
                    throw AppDatabaseError.foodDeleted
                }
                guard food.basis == entry.basis else { throw AppDatabaseError.basisDiffers }
                entry.name = food.name
                entry.brand = food.brand
                entry.source = food.source
                entry.barcode = food.barcode
                entry.cnfId = food.cnfId
                entry.servingLabel = food.servingLabel
                entry.nutrients = food.nutrients
                try entry.update(db)
            }
        }
    }

    /// The units allowed when editing a past entry: the base unit, the
    /// entry's own copied portion, the linked food's current portions when
    /// its basis still matches, then `serving`.
    func editUnits(entryID: Int64) throws -> [AmountUnit] {
        try reader.read { db in try Self.editUnits(db, entry: Self.entry(db, id: entryID)) }
    }

    /// Changes an entry's amount, and its slot when given, in one write. The
    /// unit must come from `editUnits`. The entry's nutrient values never
    /// change here.
    func updateEntry(id: Int64, quantity: Double, unit: AmountUnit, slot: Slot? = nil) throws {
        guard quantity > 0 else { throw AppDatabaseError.quantityNotPositive }
        try writer.write { db in
            var entry = try Self.entry(db, id: id)
            guard try Self.editUnits(db, entry: entry).contains(unit) else {
                throw AppDatabaseError.unitNotAllowed
            }
            entry.quantity = quantity
            entry.amountUnit = unit
            if let slot { entry.slot = slot }
            try entry.update(db)
            if slot != nil { try Self.deleteEmptyHiddenSlots(db) }
        }
    }

    /// Moves an entry to another slot on the same date. It keeps every other
    /// column, `created_at` included, so it sits among the target slot's
    /// entries in the order they were logged, and "last used" doesn't change.
    func moveEntry(id: Int64, to slot: Slot) throws {
        try writer.write { db in
            var entry = try Self.entry(db, id: id)
            guard entry.slot != slot else { return }
            entry.slot = slot
            try entry.update(db)
            try Self.deleteEmptyHiddenSlots(db)
        }
    }

    func deleteEntry(id: Int64) throws {
        try writer.write { db in
            _ = try LogEntry.deleteOne(db, key: id)
            try Self.deleteEmptyHiddenSlots(db)
        }
    }

    /// Copies the entries and drinks of one slot to another, each in the
    /// source order, with one shared `created_at`. Copies keep their stored
    /// values. With `items`, copies only those; ids from outside the source
    /// slot are ignored. Returns the number of entries and drinks copied.
    @discardableResult
    func copySlot(
        from source: (LocalDate, Slot), to target: (LocalDate, Slot), only items: Set<SlotItemID>? = nil
    ) throws -> Int {
        guard source != target else { throw AppDatabaseError.sameSlot }
        return try writer.write { db in
            let inSource = Column("date") == source.0 && Column("slot") == source.1.rawValue
            let entries = try LogEntry.filter(inSource).order(Column("created_at"), Column("id")).fetchAll(db)
                .filter { items?.contains($0.slotItemID) ?? true }
            let drinks = try DrinkEntry.filter(inSource).order(Column("created_at"), Column("id")).fetchAll(db)
                .filter { items?.contains($0.slotItemID) ?? true }
            let now = Self.now
            for var copy in entries {
                copy.id = nil
                copy.date = target.0
                copy.slot = target.1
                copy.createdAt = now
                try copy.insert(db)
            }
            for var copy in drinks {
                copy.id = nil
                copy.date = target.0
                copy.slot = target.1
                copy.createdAt = now
                try copy.insert(db)
            }
            return entries.count + drinks.count
        }
    }

    // MARK: Meals

    @discardableResult
    func createMeal(name: String) throws -> Meal {
        let name = try Self.mealName(name)
        return try writer.write { db in
            let now = Self.now
            var meal = Meal(name: name, createdAt: now, updatedAt: now)
            try meal.insert(db)
            return meal
        }
    }

    /// Renames a meal, or a recipe and its linked food.
    func renameMeal(id: Int64, name: String) throws {
        let name = try Self.mealName(name)
        try writer.write { db in
            var meal = try Self.meal(db, id: id)
            let now = Self.now
            meal.name = name
            meal.updatedAt = now
            try meal.update(db)
            if let foodID = meal.recipeFoodId, var food = try Food.fetchOne(db, key: foodID) {
                food.name = name
                food.updatedAt = now
                try food.update(db)
            }
        }
    }

    /// Removes the meal and its items. Entries logged from it stay. For a
    /// recipe it deletes the linked food, and the foreign keys remove the
    /// recipe, its ingredients, and the recipe from any meal.
    func deleteMeal(id: Int64) throws {
        try writer.write { db in
            if let foodID = try Meal.fetchOne(db, key: id)?.recipeFoodId {
                try Food.deleteOne(db, key: foodID)
                // It may have been the last everyday food of a removed slot.
                try Self.deleteEmptyHiddenSlots(db)
            } else {
                try Meal.deleteOne(db, key: id)
            }
        }
    }

    /// Appends a saved food to a meal or a recipe. The unit must be one of
    /// the food's `availableUnits`; the item keeps the food's basis. Throws
    /// `recipeInRecipe` when both are recipes.
    @discardableResult
    func addMealItem(mealID: Int64, foodID: Int64, quantity: Double, unit: AmountUnit) throws -> MealItem {
        guard quantity > 0 else { throw AppDatabaseError.quantityNotPositive }
        return try writer.write { db in
            var meal = try Self.meal(db, id: mealID)
            let food = try Self.checkedFood(db, id: foodID, unit: unit)
            if meal.isRecipe { try Self.checkNotRecipe(db, food: food) }
            let last = try Int.fetchOne(
                db, sql: "SELECT max(sort_order) FROM meal_item WHERE meal_id = ?", arguments: [mealID])
            var item = MealItem(
                mealId: mealID, foodId: foodID, quantity: quantity, unitCode: unit.code,
                basis: food.basis, sortOrder: (last ?? -1) + 1)
            item.amountUnit = unit
            try item.insert(db)
            meal.updatedAt = Self.now
            try meal.update(db)
            try Self.refreshRecipe(db, mealID: mealID)
            return item
        }
    }

    /// Changes an item's amount. The unit must be one of the food's current
    /// `availableUnits`; the item takes the food's current basis.
    func updateMealItem(id: Int64, quantity: Double, unit: AmountUnit) throws {
        guard quantity > 0 else { throw AppDatabaseError.quantityNotPositive }
        try writer.write { db in
            guard var item = try MealItem.fetchOne(db, key: id) else { throw AppDatabaseError.notFound }
            let food = try Self.checkedFood(db, id: item.foodId, unit: unit)
            item.quantity = quantity
            item.amountUnit = unit
            item.basis = food.basis
            try item.update(db)
            try Self.touchMeal(db, id: item.mealId)
            try Self.refreshRecipe(db, mealID: item.mealId)
        }
    }

    func deleteMealItem(id: Int64) throws {
        try writer.write { db in
            guard let item = try MealItem.fetchOne(db, key: id) else { return }
            try item.delete(db)
            try Self.touchMeal(db, id: item.mealId)
            try Self.refreshRecipe(db, mealID: item.mealId)
        }
    }

    /// Puts a meal's items in the order of `ids`, which must list every
    /// item of the meal exactly once.
    func reorderMealItems(mealID: Int64, ids: [Int64]) throws {
        try writer.write { db in
            let items = try Self.mealItems(db, mealID: mealID)
            guard ids.count == items.count, Set(ids) == Set(items.compactMap(\.id)) else {
                throw AppDatabaseError.notFound
            }
            for var item in items {
                guard let index = ids.firstIndex(of: item.id!), item.sortOrder != index else { continue }
                item.sortOrder = index
                try item.update(db)
            }
            try Self.touchMeal(db, id: mealID)
        }
    }

    /// Saves a slot's entries as a new meal, in their logged order. It skips
    /// quick adds, entries whose food was deleted, recipes with no
    /// ingredients, and entries whose amount no longer fits the food
    /// (`AmountMath.resolve`), and the slot's drinks, which can't be meal
    /// items, and returns how many it skipped. Throws `nothingToSave` when it would save no item.
    @discardableResult
    func saveSlotAsMeal(name: String, date: LocalDate, slot: Slot) throws -> (meal: Meal, skipped: Int) {
        let name = try Self.mealName(name)
        return try writer.write { db in
            let (items, skipped) = try Self.slotItems(db, date: date, slot: slot)
            let now = Self.now
            var meal = Meal(name: name, createdAt: now, updatedAt: now)
            try meal.insert(db)
            for var item in items {
                item.mealId = meal.id!
                try item.insert(db)
            }
            return (meal, skipped)
        }
    }

    /// A slot's entries as meal items, in their logged order, without a meal
    /// ID, and the number of entries and drinks that can't be one
    /// (`saveSlotAsMeal`).
    static func slotItems(_ db: Database, date: LocalDate, slot: Slot) throws -> (items: [MealItem], skipped: Int) {
        let entries = try LogEntry
            .filter(Column("date") == date && Column("slot") == slot.rawValue)
            .order(Column("created_at"), Column("id"))
            .fetchAll(db)
        var items: [MealItem] = []
        for entry in entries {
            guard entry.kind == .food, let foodID = entry.foodId,
                  let food = try Food.fetchOne(db, key: foodID),
                  try !Meal.isEmptyRecipe(db, foodID: foodID),
                  let unit = AmountMath.resolve(
                    unit: entry.amountUnit, itemBasis: entry.basis, foodBasis: food.basis,
                    portions: try Self.portions(db, foodID: foodID).map(\.value))
            else { continue }
            var item = MealItem(
                mealId: 0, foodId: foodID, quantity: entry.quantity, unitCode: unit.code,
                basis: food.basis, sortOrder: items.count)
            item.amountUnit = unit
            items.append(item)
        }
        guard !items.isEmpty else { throw AppDatabaseError.nothingToSave }
        let drinks = try DrinkEntry
            .filter(Column("date") == date && Column("slot") == slot.rawValue)
            .fetchCount(db)
        return (items, entries.count - items.count + drinks)
    }

    /// Logs every item of a meal into a slot, in item order, with one shared
    /// `created_at`, copying each food's current values. If any item is
    /// unavailable, it throws `mealItemUnavailable`, or `recipeEmpty` for a
    /// recipe with no ingredients, and logs nothing.
    /// Returns the number logged.
    @discardableResult
    func logMeal(id: Int64, date: LocalDate, slot: Slot) throws -> Int {
        try writer.write { db in
            _ = try Self.meal(db, id: id)
            let items = try Self.mealItems(db, mealID: id)
            guard !items.isEmpty else { throw AppDatabaseError.mealEmpty }
            let now = Self.now
            for item in items {
                // The foreign key removes items with their food, so it exists.
                guard let food = try Food.fetchOne(db, key: item.foodId) else { throw AppDatabaseError.notFound }
                guard try !Meal.isEmptyRecipe(db, foodID: item.foodId) else {
                    throw AppDatabaseError.recipeEmpty(name: food.name)
                }
                let portions = try Self.portions(db, foodID: item.foodId).map(\.value)
                guard let unit = AmountMath.resolve(
                    unit: item.amountUnit, itemBasis: item.basis, foodBasis: food.basis, portions: portions)
                else {
                    throw AppDatabaseError.mealItemUnavailable(name: food.name)
                }
                var entry = Self.foodEntry(
                    food, date: date, slot: slot, createdAt: now, quantity: item.quantity, unit: unit)
                try entry.insert(db)
            }
            return items.count
        }
    }

    /// One meal item and its food as it is now, for editing the amount.
    func mealItem(id: Int64) throws -> (item: MealItem, food: FoodDetail) {
        try reader.read { db in
            guard let item = try MealItem.fetchOne(db, key: id),
                  let food = try FoodDetailRequest(foodID: item.foodId).fetch(db)
            else { throw AppDatabaseError.notFound }
            return (item, food)
        }
    }

    /// The number of saved meals, not items, that use a food. Everyday lists
    /// aren't counted (`isInEverydayMeal`).
    func mealCount(usingFoodID foodID: Int64) throws -> Int {
        try reader.read { db in
            try Int.fetchOne(
                db, sql: """
                    SELECT COUNT(DISTINCT meal_id) FROM meal_item JOIN meal ON meal.id = meal_item.meal_id
                    WHERE meal_item.food_id = ? AND meal.everyday_slot IS NULL
                    """,
                arguments: [foodID]) ?? 0
        }
    }

    // MARK: Recipes

    /// Creates a recipe with 1 serving and no ingredients. Ingredients are
    /// added, changed and removed with the meal item functions.
    @discardableResult
    func createRecipe(name: String) throws -> Meal {
        let name = try Self.mealName(name)
        return try writer.write { db in try Self.insertRecipe(db, name: name) }
    }

    /// Creates a recipe from a meal's or a recipe's items, in their order.
    /// From a meal it starts at 1 serving; from a recipe (Duplicate) it takes
    /// the recipe's servings. The source doesn't change. Throws, and creates
    /// nothing, when the source is empty or an item is unavailable or is a
    /// recipe.
    @discardableResult
    func createRecipe(name: String, fromMealID mealID: Int64) throws -> Meal {
        let name = try Self.mealName(name)
        return try writer.write { db in
            let source = try Self.meal(db, id: mealID)
            let items = try Self.mealItems(db, mealID: mealID)
            guard !items.isEmpty else { throw AppDatabaseError.mealEmpty }
            let recipe = try Self.insertRecipe(db, name: name, servings: source.servings ?? 1)
            for (index, var item) in items.enumerated() {
                guard let food = try Food.fetchOne(db, key: item.foodId) else { throw AppDatabaseError.notFound }
                try Self.checkNotRecipe(db, food: food)
                guard let unit = AmountMath.resolve(
                    unit: item.amountUnit, itemBasis: item.basis, foodBasis: food.basis,
                    portions: try Self.portions(db, foodID: item.foodId).map(\.value))
                else {
                    throw AppDatabaseError.mealItemUnavailable(name: food.name)
                }
                item.id = nil
                item.mealId = recipe.id!
                item.amountUnit = unit
                item.sortOrder = index
                try item.insert(db)
            }
            try Self.refreshRecipe(db, mealID: recipe.id!)
            return recipe
        }
    }

    /// Changes how many servings a recipe makes.
    func setServings(mealID: Int64, servings: Double) throws {
        guard servings > 0, servings.isFinite else { throw AppDatabaseError.servingsNotPositive }
        try writer.write { db in
            var recipe = try Self.meal(db, id: mealID)
            guard recipe.isRecipe else { throw AppDatabaseError.notFound }
            recipe.servings = servings
            recipe.updatedAt = Self.now
            try recipe.update(db)
            try Self.refreshRecipe(db, mealID: mealID)
        }
    }

    /// `servings` is a stored value, which the `meal` CHECK and
    /// `setServings` keep above 0.
    static func insertRecipe(_ db: Database, name: String, servings: Double = 1) throws -> Meal {
        let now = Self.now
        var food = Food(
            id: nil, name: name, source: .manual, basis: .serving, kcal: 0, protein: 0, fat: 0, carbs: 0,
            createdAt: now, updatedAt: now)
        try food.insert(db)
        var recipe = Meal(name: name, createdAt: now, updatedAt: now, recipeFoodId: food.id, servings: servings)
        try recipe.insert(db)
        return recipe
    }

    /// Works out a recipe's linked food again. Every write that can change
    /// an ingredient or the servings calls it in the same transaction.
    ///
    /// With no ingredients, or when one is unavailable, the sum would be too
    /// low, so the food keeps its last values. Does nothing for a plain meal.
    static func refreshRecipe(_ db: Database, mealID: Int64) throws {
        let detail = try MealDetail.fetch(db, meal: Self.meal(db, id: mealID))
        guard var food = detail.recipeFood, let servings = detail.meal.servings, detail.canLog else { return }
        let nutrients = RecipeMath.perServing(ingredients: detail.items.compactMap(\.totals), servings: servings)
        // Unchanged values leave `updated_at` alone, so the launch fill-in
        // can check recipes again without touching them.
        guard nutrients != food.nutrients else { return }
        food.nutrients = nutrients
        food.updatedAt = Self.now
        try food.update(db)
    }

    private static func recipes(_ db: Database, usingFoodID foodID: Int64) throws -> [Meal] {
        try Meal.fetchAll(
            db,
            sql: """
                SELECT * FROM meal
                WHERE recipe_food_id IS NOT NULL
                  AND id IN (SELECT meal_id FROM meal_item WHERE food_id = ?)
                ORDER BY name COLLATE NOCASE, id
                """,
            arguments: [foodID])
    }

    private static func checkNotRecipe(_ db: Database, food: Food) throws {
        guard try Meal.filter(Column("recipe_food_id") == food.id).isEmpty(db) else {
            throw AppDatabaseError.recipeInRecipe(name: food.name)
        }
    }

    // MARK: Filling in nutrients

    /// Fills in the `NutrientField`s of past foods and entries, which were
    /// saved before Trim stored them, from CNF and the offline Open Food
    /// Facts copy. Only rows whose `NutrientField` values are all NULL are
    /// touched, and only those columns are written, so a value typed in is never
    /// changed:
    ///
    /// * a row with a CNF code and basis `g` gets that CNF food's values;
    /// * a row from Open Food Facts with a barcode and basis `g` or `ml`
    ///   gets the offline product's values, mapped by `OFFMapper`, when the
    ///   mapped basis is the row's.
    ///
    /// Recipes that use a filled food are worked out again, and so is every
    /// recipe with an unknown protein, fat or carbs: before v8 one unknown
    /// ingredient made the recipe's value unknown, and now it adds 0
    /// (`RecipeMath`). A recipe whose values don't change isn't written. Runs at launch
    /// and after an import or undo, in one transaction; never uses the
    /// network. Returns the number of foods and entries filled.
    @discardableResult
    func fillNutrients(cnf: CNFDatabase?, off: OFFDatabase?) throws -> Int {
        try writer.write { db in
            var cnfValues: [Int: Nutrients?] = [:]
            var offDrafts: [String: FoodDraft?] = [:]
            func values(cnfID: Int?, source: FoodSource?, barcode: String?, basis: Basis) throws -> Nutrients? {
                if let cnfID, basis == .g {
                    if let cached = cnfValues[cnfID] { return cached }
                    let found = try cnf?.food(id: cnfID)?.per100g
                    cnfValues.updateValue(found, forKey: cnfID)
                    return found
                }
                if source == .off, let barcode, basis != .serving {
                    let draft: FoodDraft?
                    if let cached = offDrafts[barcode] {
                        draft = cached
                    } else {
                        draft = try off?.product(barcode: barcode).flatMap { OFFMapper.draft(from: $0, barcode: barcode) }
                        offDrafts.updateValue(draft, forKey: barcode)
                    }
                    // Only when the product's basis is this row's: rows with
                    // the same barcode can differ.
                    return draft.flatMap { $0.basis == basis ? $0.per100OrServing : nil }
                }
                return nil
            }
            /// Copies the `NutrientField` values; false when the source has none.
            func fill(_ target: inout Nutrients, from source: Nutrients) -> Bool {
                var any = false
                for field in NutrientField.allCases {
                    target[keyPath: field.keyPath] = source[keyPath: field.keyPath]
                    any = any || source[keyPath: field.keyPath] != nil
                }
                return any
            }

            let allUnknown = NutrientField.allCases.map { "\($0.rawValue) IS NULL" }.joined(separator: " AND ")
            let eligible = """
                \(allUnknown) AND ((cnf_id IS NOT NULL AND basis = 'g')
                  OR (source = 'off' AND barcode IS NOT NULL AND basis IN ('g', 'ml')))
                """
            var filled = 0
            var filledFoodIDs: [Int64] = []
            for var food in try Food.filter(sql: eligible).fetchAll(db) {
                guard let found = try values(
                    cnfID: food.cnfId, source: food.source, barcode: food.barcode, basis: food.basis) else { continue }
                var nutrients = food.nutrients
                guard fill(&nutrients, from: found) else { continue }
                food.nutrients = nutrients
                try food.update(db)
                filled += 1
                if let id = food.id {
                    filledFoodIDs.append(id)
                }
            }
            for var entry in try LogEntry.filter(sql: eligible).fetchAll(db) {
                guard let found = try values(
                    cnfID: entry.cnfId, source: entry.source, barcode: entry.barcode, basis: entry.basis) else { continue }
                var nutrients = entry.nutrients
                guard fill(&nutrients, from: found) else { continue }
                entry.nutrients = nutrients
                try entry.update(db)
                filled += 1
            }
            var recipeIDs: Set<Int64> = []
            for foodID in filledFoodIDs {
                recipeIDs.formUnion(try Self.recipes(db, usingFoodID: foodID).compactMap(\.id))
            }
            recipeIDs.formUnion(try Int64.fetchAll(db, sql: """
                SELECT meal.id FROM meal JOIN food ON food.id = meal.recipe_food_id
                WHERE food.protein IS NULL OR food.fat IS NULL OR food.carbs IS NULL
                """))
            for mealID in recipeIDs {
                try Self.refreshRecipe(db, mealID: mealID)
            }
            return filled
        }
    }

    // MARK: Exercise

    @discardableResult
    func addExercise(date: LocalDate, description: String, kcal: Double) throws -> ExerciseEntry {
        try writer.write { db in
            var entry = ExerciseEntry(date: date, description: description, kcal: kcal, createdAt: Self.now)
            try entry.insert(db)
            return entry
        }
    }

    /// Saves an edit of `opened`, the entry as it was read. A sync may have
    /// changed the stored one since. A nil `kcal` keeps the stored calories.
    /// Throws `notFound` when the row now holds another workout: SQLite gives
    /// the ID of a deleted last row to the next one.
    func updateExercise(_ opened: ExerciseEntry, description: String, kcal: Double?) throws {
        try writer.write { db in
            guard var entry = try ExerciseEntry.fetchOne(db, key: opened.id), entry.healthUuid == opened.healthUuid
            else { throw AppDatabaseError.notFound }
            entry.description = description
            if let kcal, kcal != entry.kcal {
                entry.kcalEdited = entry.isSynced
                entry.kcal = kcal
            }
            try entry.update(db)
        }
    }

    /// A synced workout is also remembered, so that a later sync doesn't add
    /// it back and the user can restore it.
    func deleteExercise(id: Int64) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT OR REPLACE INTO health_deleted
                        (health_uuid, date, description, source_name, start_at, end_at)
                    SELECT health_uuid, date, description, source_name, start_at, end_at FROM exercise_entry
                    WHERE id = ? AND health_uuid IS NOT NULL
                    """,
                arguments: [id])
            try ExerciseEntry.deleteOne(db, key: id)
        }
    }

    // MARK: Apple Health

    /// Starts copying workouts that start at `since` or later, or stops with
    /// nil. Workouts already copied stay.
    func setHealthSync(since: Date?) throws {
        try writer.write { db in
            if let since {
                try AppSettings.write(db, key: .healthSince, value: String(since.timeIntervalSince1970))
            } else {
                try AppSettings.delete(db, key: .healthSince)
            }
            try AppSettings.delete(db, key: .healthAnchor)
        }
    }

    /// What the next sync starts from, or nil when there is nothing to sync:
    /// Apple Health or exercise tracking is off.
    func healthSyncState() throws -> HealthSyncState? {
        try reader.read(HealthSyncState.fetch)
    }

    /// Saves one sync's result. `expected` is the state its query used; when
    /// the stored one differs, nothing is written and the result is false.
    /// That covers two syncs at once, and a sync that finishes after an
    /// import, a factory reset or turning Apple Health off. A nil
    /// `newAnchor` keeps the stored one.
    @discardableResult
    func applyWorkouts(
        _ workouts: [HealthWorkout], deleted: [UUID], newAnchor: String?, expected: HealthSyncState
    ) throws -> Bool {
        try writer.write { db in
            guard try HealthSyncState.fetch(db) == expected else { return false }
            for uuid in deleted {
                try db.execute(sql: "DELETE FROM exercise_entry WHERE health_uuid = ?", arguments: [uuid.uuidString])
            }
            for workout in workouts where try !Self.isKnown(workout, db) {
                var entry = workout.entry
                try entry.insert(db)
            }
            if let newAnchor {
                try AppSettings.write(db, key: .healthAnchor, value: newAnchor)
            }
            return true
        }
    }

    /// Puts back a workout deleted in Trim, as Health has it now. It returns
    /// to the day it was on. Does nothing if it is no longer deleted.
    func restoreWorkout(_ workout: HealthWorkout) throws {
        try writer.write { db in
            guard let deleted = try DeletedWorkout.fetchOne(db, key: workout.id.uuidString) else { return }
            try deleted.delete(db)
            var entry = workout.entry
            entry.date = deleted.date
            try entry.insert(db)
        }
    }

    /// True when the workout already has a row or was deleted in Trim. The
    /// same app, start and end also match, because IDs may change on a new
    /// phone; the stored one then takes the new ID, so that a deletion in
    /// Health and a restore still find it. Times match within a second.
    private static func isKnown(_ workout: HealthWorkout, _ db: Database) throws -> Bool {
        let uuid = workout.id.uuidString
        let match = """
            health_uuid = :uuid
            OR (source_name = :source AND abs(start_at - :start) < 1 AND abs(end_at - :end) < 1)
            """
        let arguments: StatementArguments = [
            "uuid": uuid, "source": workout.sourceName,
            "start": workout.start.timeIntervalSince1970, "end": workout.end.timeIntervalSince1970,
        ]
        let deleted = try DeletedWorkout.filter(sql: match, arguments: arguments).fetchAll(db)
        if let first = deleted.first {
            if !deleted.contains(where: { $0.healthUuid == uuid }) {
                try db.execute(
                    sql: "UPDATE health_deleted SET health_uuid = ? WHERE health_uuid = ?",
                    arguments: [uuid, first.healthUuid])
            }
            return true
        }
        let rows = try ExerciseEntry.filter(sql: match, arguments: arguments).fetchAll(db)
        if rows.contains(where: { $0.healthUuid == uuid }) { return true }
        guard var row = rows.first else { return false }
        row.healthUuid = uuid
        try row.update(db)
        return true
    }

    /// The IDs of synced workouts from `start` on that still have no
    /// calories, from Health or from the user.
    func workoutsWithoutCalories(from start: Date) throws -> Set<UUID> {
        try reader.read { db in
            let ids = try String.fetchAll(
                db, sql: """
                    SELECT health_uuid FROM exercise_entry
                    WHERE health_uuid IS NOT NULL AND kcal = 0 AND kcal_edited = 0 AND start_at >= ?
                    """,
                arguments: [start.timeIntervalSince1970])
            return Set(ids.compactMap(UUID.init(uuidString:)))
        }
    }

    /// Fills in calories that reached Health after their workout did.
    func fillWorkoutCalories(_ workouts: [HealthWorkout]) throws {
        try writer.write { db in
            for workout in workouts where workout.wholeKcal > 0 {
                try db.execute(
                    sql: "UPDATE exercise_entry SET kcal = ? WHERE health_uuid = ? AND kcal = 0 AND kcal_edited = 0",
                    arguments: [workout.wholeKcal, workout.id.uuidString])
            }
        }
    }

    /// Counts this workout instead of the ones it overlaps.
    func countWorkout(id: Int64) throws {
        try writer.write { db in
            guard var chosen = try ExerciseEntry.fetchOne(db, key: id) else { throw AppDatabaseError.notFound }
            let others = try ExerciseEntry
                .filter(Column("date") == chosen.date && Column("id") != id && Column("preferred") == true)
                .fetchAll(db)
            for var other in others where WorkoutOverlap.isPair(chosen, other) {
                other.preferred = false
                try other.update(db)
            }
            chosen.preferred = true
            try chosen.update(db)
        }
    }

    // MARK: Steps

    /// Starts copying steps from `since` on, or stops with nil. Days already
    /// copied stay, but show only while steps are on.
    func setStepsSince(_ since: LocalDate?) throws {
        try writer.write { db in
            if let since {
                try AppSettings.write(db, key: .stepsSince, value: since.iso)
            } else {
                try AppSettings.delete(db, key: .stepsSince)
            }
        }
    }

    /// Sets the steps a day that add no calories. Nil goes back to the default.
    func setStepBaseline(_ steps: Double?) throws {
        if let steps, !AppSettings.isValidStepBaseline(steps) { throw AppDatabaseError.stepBaselineOutOfRange }
        try writer.write { db in
            if let steps {
                try AppSettings.write(db, key: .stepBaseline, value: String(Int(steps)))
            } else {
                try AppSettings.delete(db, key: .stepBaseline)
            }
        }
    }

    /// Sets the steps a day to aim for, or clears it with nil.
    func setStepGoal(_ steps: Double?) throws {
        if let steps, !AppSettings.isValidStepGoal(steps) { throw AppDatabaseError.stepGoalOutOfRange }
        try writer.write { db in
            if let steps {
                try AppSettings.write(db, key: .stepGoal, value: String(Int(steps)))
            } else {
                try AppSettings.delete(db, key: .stepGoal)
            }
        }
    }

    /// What the next step sync starts from, or nil when steps or exercise
    /// tracking is off.
    func stepSyncState(now: Date) throws -> StepSyncState? {
        try reader.read { try StepSyncState.fetch($0, now: now) }
    }

    /// Saves one sync's steps: every step of each day, and those outside
    /// workouts. `expected` is the state its queries used; when it has changed,
    /// nothing is written and the result is false. That covers a workout added
    /// meanwhile, an import and turning steps off.
    @discardableResult
    func saveSteps(
        all: [LocalDate: Int], everyday: [LocalDate: Int], expected: StepSyncState, now: Date
    ) throws -> Bool {
        try writer.write { db in
            guard try StepSyncState.fetch(db, now: now) == expected else { return false }
            let height = try AppSettings.fetch(db).heightCm
            for (date, steps) in all where expected.includes(date) {
                let weight = try ExerciseWeightRequest(date: date).fetch(db)
                try DaySteps(
                    date: date, steps: steps,
                    // None left means every step was in a workout. Steps taken
                    // between the two queries can make it the larger one.
                    everydaySteps: min(everyday[date] ?? 0, steps),
                    kcalPerStep: StepMath.kcalPerStep(weightKg: weight?.value, heightCm: height)
                ).upsert(db)
            }
            return true
        }
    }

    // MARK: Drinks

    /// Logs `count` drinks of `volume` mL at `abv` percent, in `slot`, or
    /// with no slot. The kcal and carbs are worked out now and stored.
    /// `customKcal`, the calories of one drink, is required for a custom
    /// drink and ignored for the other types.
    @discardableResult
    func addDrink(
        date: LocalDate, type: DrinkType, subtype: String, abv: Double, volume: Double, count: Int,
        slot: Slot? = nil, customKcal: Double? = nil
    ) throws -> DrinkEntry {
        let estimate = try Self.drinkEstimate(
            type: type, subtype: subtype, abv: abv, volume: volume, count: count, customKcal: customKcal)
        return try writer.write { db in
            var entry = DrinkEntry(
                date: date, createdAt: Self.now, type: type, subtype: subtype, abv: abv,
                volumeMl: volume, count: count, kcal: estimate.kcal, carbs: estimate.carbs, slot: slot)
            try entry.insert(db)
            return entry
        }
    }

    /// Changes a drink and works its kcal and carbs out again. It keeps its
    /// date and `created_at`. `slot` is always written: nil means no slot,
    /// not "keep". A removed slot goes once its last entry or drink leaves.
    func updateDrink(
        id: Int64, type: DrinkType, subtype: String, abv: Double, volume: Double, count: Int, slot: Slot?,
        customKcal: Double? = nil
    ) throws {
        let estimate = try Self.drinkEstimate(
            type: type, subtype: subtype, abv: abv, volume: volume, count: count, customKcal: customKcal)
        try writer.write { db in
            guard var entry = try DrinkEntry.fetchOne(db, key: id) else { throw AppDatabaseError.notFound }
            entry.type = type
            entry.subtype = subtype
            entry.abv = abv
            entry.volumeMl = volume
            entry.count = count
            entry.kcal = estimate.kcal
            entry.carbs = estimate.carbs
            entry.slot = slot
            try entry.update(db)
            try Self.deleteEmptyHiddenSlots(db)
        }
    }

    func deleteDrink(id: Int64) throws {
        try writer.write { db in
            _ = try DrinkEntry.deleteOne(db, key: id)
            try Self.deleteEmptyHiddenSlots(db)
        }
    }

    /// Checks a drink's values and estimates its kcal and carbs.
    private static func drinkEstimate(
        type: DrinkType, subtype: String, abv: Double, volume: Double, count: Int, customKcal: Double?
    ) throws -> (kcal: Double, carbs: Double) {
        guard let catalog = DrinkSubtype.find(type: type, code: subtype) else {
            throw AppDatabaseError.drinkSubtypeUnknown
        }
        guard abv >= 0, abv < 100 else { throw AppDatabaseError.abvOutOfRange }
        guard volume > 0 else { throw AppDatabaseError.quantityNotPositive }
        guard count >= 1 else { throw AppDatabaseError.countNotPositive }
        if type == .custom {
            guard let customKcal, customKcal.isFinite, customKcal >= 0 else {
                throw AppDatabaseError.drinkKcalInvalid
            }
            return DrinkMath.customEstimate(kcalPerDrink: customKcal, abv: abv, volume: volume, count: count)
        }
        return DrinkMath.estimate(subtype: catalog, abv: abv, volume: volume, count: count)
    }

    // MARK: Meal slots

    enum SlotRemoval: Equatable {
        /// The slot had no entries, drinks or everyday foods, so its row was
        /// deleted.
        case deleted
        /// The slot has some, so it was hidden and they were kept.
        case hidden
    }

    /// How much a slot is used: its entries and drinks together, the days
    /// they are on, and whether it has everyday foods.
    struct SlotUsage: Equatable, Sendable {
        /// Entries plus drinks.
        var entries: Int
        var days: Int
        var hasEverydayMeal = false
    }

    func mealSlots() throws -> MealSlots {
        try reader.read(MealSlots.fetch)
    }

    /// Adds a slot after the visible ones. When a hidden slot already has
    /// this name, that slot is restored and returned instead, so a removed
    /// slot and its entries never end up with a twin.
    @discardableResult
    func addSlot(name: String) throws -> MealSlot {
        let name = try Self.slotName(name)
        return try writer.write { db in
            let slots = try MealSlots.fetch(db)
            if let match = slots.visible.first(where: { Self.sameSlotName($0.name, name) }) {
                throw AppDatabaseError.slotNameTaken(name: match.name, hidden: false)
            }
            if let match = slots.hidden.first(where: { Self.sameSlotName($0.name, name) }) {
                return try Self.restore(db, match, slots: slots)
            }
            let slot = MealSlot(
                slot: Slot(rawValue: UUID().uuidString.lowercased()), name: name,
                sortOrder: slots.visible.count, hidden: false)
            try slot.insert(db)
            // Shifts the hidden slots after the new one.
            try Self.writeOrder(db, slots.visible + [slot] + slots.hidden)
            return slot
        }
    }

    /// Renames a slot. Its past entries show the new name too. Names are
    /// unique across all slots, hidden ones included, trimmed and ignoring
    /// case.
    func renameSlot(_ slot: Slot, name: String) throws {
        let name = try Self.slotName(name)
        try writer.write { db in
            let slots = try MealSlots.fetch(db)
            guard var target = slots.slot(slot) else { throw AppDatabaseError.notFound }
            if let other = slots.all.first(where: { $0.slot != slot && Self.sameSlotName($0.name, name) }) {
                throw AppDatabaseError.slotNameTaken(name: other.name, hidden: other.hidden)
            }
            target.name = name
            try target.update(db)
        }
    }

    /// Puts the visible slots in this order, with the hidden ones after
    /// them in their current order. `visible` must hold exactly the current
    /// visible slots, or it throws `slotsChanged`.
    ///
    /// Every slot edit keeps the hidden slots after the visible ones: a
    /// slot moves to the end when it is hidden, and an added or restored
    /// slot goes after the visible ones.
    func reorderSlots(_ visible: [Slot]) throws {
        try writer.write { db in
            let slots = try MealSlots.fetch(db)
            let current = slots.visible.map(\.slot)
            guard visible.count == current.count, Set(visible) == Set(current) else {
                throw AppDatabaseError.slotsChanged
            }
            try Self.writeOrder(db, visible.compactMap(slots.slot) + slots.hidden)
        }
    }

    /// Deletes a slot with no entries, drinks or everyday foods, or hides one
    /// that has some.
    /// The last visible slot can't be removed.
    @discardableResult
    func removeSlot(_ slot: Slot) throws -> SlotRemoval {
        try writer.write { db in
            let slots = try MealSlots.fetch(db)
            guard var target = slots.slot(slot) else { throw AppDatabaseError.notFound }
            if !target.hidden && slots.visible.count == 1 { throw AppDatabaseError.lastVisibleSlot }
            let inSlot = Column("slot") == slot.rawValue
            let used = try LogEntry.filter(inSlot).fetchCount(db) + DrinkEntry.filter(inSlot).fetchCount(db) > 0
            if try used || Self.hasEverydayMeal(db, slot: slot) {
                target.hidden = true
                try target.update(db)
                try Self.writeOrder(
                    db,
                    slots.visible.filter { $0.slot != slot } + slots.hidden.filter { $0.slot != slot } + [target])
                return .hidden
            }
            try target.delete(db)
            return .deleted
        }
    }

    /// Counts a slot's entries and drinks, and the distinct days they are
    /// on, for the delete warning. An unknown slot gives zero for both.
    func slotUsage(_ slot: Slot) throws -> SlotUsage {
        try reader.read { db in
            let row = try Row.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*), COUNT(DISTINCT date) FROM (
                        SELECT date FROM log_entry WHERE slot = ?
                        UNION ALL
                        SELECT date FROM drink_entry WHERE slot = ?)
                    """,
                arguments: [slot.rawValue, slot.rawValue])
            return SlotUsage(
                entries: row?[0] ?? 0, days: row?[1] ?? 0,
                hasEverydayMeal: try Self.hasEverydayMeal(db, slot: slot))
        }
    }

    /// Deletes a removed (hidden) slot and every entry and drink logged in
    /// it, and returns the number of entries and drinks deleted. It can't be
    /// undone. The slot's everyday list goes too, by its foreign key. Foods,
    /// saved meals and recipes are kept. A visible slot is refused, so its
    /// entries can't be deleted this way.
    @discardableResult
    func deleteRemovedSlot(_ slot: Slot) throws -> Int {
        try writer.write { db in
            guard let target = try MealSlots.fetch(db).slot(slot) else { throw AppDatabaseError.notFound }
            guard target.hidden else { throw AppDatabaseError.slotNotRemoved }
            // Entries and drinks first: `log_entry.slot` and
            // `drink_entry.slot` reference `meal_slot.key`.
            let inSlot = Column("slot") == slot.rawValue
            let deleted = try LogEntry.filter(inSlot).deleteAll(db) + DrinkEntry.filter(inSlot).deleteAll(db)
            try target.delete(db)
            return deleted
        }
    }

    /// Makes a hidden slot visible again, after the visible slots.
    func restoreSlot(_ slot: Slot) throws {
        try writer.write { db in
            let slots = try MealSlots.fetch(db)
            guard let target = slots.slot(slot) else { throw AppDatabaseError.notFound }
            _ = try Self.restore(db, target, slots: slots)
        }
    }

    private static func restore(_ db: Database, _ slot: MealSlot, slots: MealSlots) throws -> MealSlot {
        guard slot.hidden else { return slot }
        if let other = slots.visible.first(where: { sameSlotName($0.name, slot.name) }) {
            throw AppDatabaseError.slotNameTaken(name: other.name, hidden: false)
        }
        var restored = slot
        restored.hidden = false
        try restored.update(db)
        try writeOrder(db, slots.visible + [restored] + slots.hidden.filter { $0.slot != slot.slot })
        restored.sortOrder = slots.visible.count
        return restored
    }

    /// Writes `sort_order` as each slot's index in `ordered`, for the rows
    /// whose stored order differs.
    private static func writeOrder(_ db: Database, _ ordered: [MealSlot]) throws {
        for (index, var slot) in ordered.enumerated() where slot.sortOrder != index {
            slot.sortOrder = index
            try slot.update(db)
        }
    }

    /// Deletes every hidden slot that no entry or drink uses any more, so a
    /// removed slot goes away once its last entry or drink is deleted or
    /// moved. One with everyday foods stays, so restoring it brings them back,
    /// until the last of those foods is deleted.
    private static func deleteEmptyHiddenSlots(_ db: Database) throws {
        // `WHERE slot IS NOT NULL` is required: a drink with no slot has a
        // NULL slot, and `x NOT IN (…, NULL)` is never true, so without it no
        // hidden slot would ever be deleted.
        try db.execute(sql: """
            DELETE FROM meal_slot
            WHERE hidden = 1
                AND key NOT IN (SELECT slot FROM log_entry)
                AND key NOT IN (SELECT slot FROM drink_entry WHERE slot IS NOT NULL)
                AND key NOT IN (
                    SELECT everyday_slot FROM meal
                    WHERE everyday_slot IS NOT NULL AND id IN (SELECT meal_id FROM meal_item))
            """)
    }

    private static func slotName(_ name: String) throws -> String {
        let trimmed = name.trimmed
        guard !trimmed.isEmpty else { throw AppDatabaseError.nameEmpty }
        return trimmed
    }

    private static func sameSlotName(_ a: String, _ b: String) -> Bool {
        a.trimmed.caseInsensitiveCompare(b.trimmed) == .orderedSame
    }


    // MARK: Settings

    /// Sets the daily goal from `today` onward, or clears it with nil. Past
    /// days keep their goal (`GoalHistory`).
    func setGoal(_ kcal: Double?, today: LocalDate = .today()) throws {
        if let kcal, kcal <= 0 { throw AppDatabaseError.goalNotPositive }
        try writer.write { db in
            // Changes dated after today exist only if the clock or time zone
            // moved back; "from today onward" wins over them.
            try db.execute(sql: "DELETE FROM goal_change WHERE effective_date > ?", arguments: [today])
            // The goal already in effect today adds no row: Settings saves
            // whenever the field loses focus. This also makes clearing with
            // no goal on record write nothing, so a first goal set later
            // still covers earlier days.
            if try GoalHistory.fetch(db).goal(on: today) == kcal { return }
            // One change per date: the last edit of the day wins.
            try db.execute(
                sql: """
                    INSERT INTO goal_change (effective_date, goal_kcal) VALUES (?, ?)
                    ON CONFLICT(effective_date) DO UPDATE SET goal_kcal = excluded.goal_kcal
                    """,
                arguments: [today, kcal])
        }
    }

    /// Sets the macro split from `today` onward, or turns it off with nil. Past
    /// days keep theirs. Follows `setGoal`.
    func setMacroGoals(_ goals: MacroGoals?, today: LocalDate = .today()) throws {
        if let goals, !goals.isValid { throw AppDatabaseError.macroGoalsInvalid }
        try writer.write { db in
            try db.execute(sql: "DELETE FROM macro_goal_change WHERE effective_date > ?", arguments: [today])
            if try MacroGoalHistory.fetch(db).goals(on: today) == goals { return }
            try db.execute(
                sql: """
                    INSERT INTO macro_goal_change (effective_date, protein, fat, carbs) VALUES (?, ?, ?, ?)
                    ON CONFLICT(effective_date) DO UPDATE
                    SET protein = excluded.protein, fat = excluded.fat, carbs = excluded.carbs
                    """,
                arguments: [today, goals?.protein, goals?.fat, goals?.carbs])
        }
    }

    func setExerciseMode(_ mode: ExerciseMode) throws {
        try writer.write { db in try AppSettings.write(db, key: .exerciseMode, value: mode.rawValue) }
    }

    /// Does nothing once a mode has been saved.
    func setExerciseModeIfUnset(_ mode: ExerciseMode) throws {
        try writer.write { db in
            try db.execute(
                sql: "INSERT OR IGNORE INTO setting (key, value) VALUES (?, ?)",
                arguments: [AppSettings.Key.exerciseMode.rawValue, mode.rawValue])
        }
    }

    /// Sets the whole percentage of exercise that adds to the budget, 1 to
    /// 99, or clears it with nil so all of it counts.
    func setExercisePercent(_ percent: Double?) throws {
        if let percent, !AppSettings.isValidExercisePercent(percent) {
            throw AppDatabaseError.exercisePercentOutOfRange
        }
        try writer.write { db in
            if let percent {
                try AppSettings.write(db, key: .exercisePercent, value: String(percent))
            } else {
                try AppSettings.delete(db, key: .exercisePercent)
            }
        }
    }

    /// Sets the most kcal exercise can add to the budget, or clears it with
    /// nil for no maximum.
    func setExerciseMaxKcal(_ kcal: Double?) throws {
        if let kcal, !AppSettings.isValidExerciseMax(kcal) { throw AppDatabaseError.exerciseMaxNotPositive }
        try writer.write { db in
            if let kcal {
                try AppSettings.write(db, key: .exerciseMaxKcal, value: String(kcal))
            } else {
                try AppSettings.delete(db, key: .exerciseMaxKcal)
            }
        }
    }

    func setAlcoholEnabled(_ enabled: Bool) throws {
        try writer.write { db in try AppSettings.write(db, key: .alcoholEnabled, value: enabled ? "1" : "0") }
    }

    func setWeekStart(_ start: WeekStart) throws {
        try writer.write { db in try AppSettings.write(db, key: .weekStart, value: start.rawValue) }
    }

    func setNutrientsEnabled(_ enabled: Bool) throws {
        try writer.write { db in try AppSettings.write(db, key: .nutrientsEnabled, value: enabled ? "1" : "0") }
    }

    /// Shows Health Canada's amounts on the Nutrients screens.
    func setNutrientTargetsEnabled(_ enabled: Bool) throws {
        try writer.write { db in try AppSettings.write(db, key: .nutrientTargets, value: enabled ? "1" : "0") }
    }

    /// Hides or shows one nutrient. Its values are saved either way.
    func setNutrientHidden(_ field: NutrientField, hidden: Bool) throws {
        try writer.write { db in
            var fields = try AppSettings.fetch(db).hiddenNutrients
            if hidden {
                fields.insert(field)
            } else {
                fields.remove(field)
            }
            try AppSettings.write(db, key: .nutrientsHidden, value: AppSettings.hiddenNutrientsValue(fields))
        }
    }

    /// Hides or shows every nutrient at once, so a few can then be picked
    /// out one by one. Their values are saved either way.
    func setAllNutrientsHidden(_ hidden: Bool) throws {
        let fields = hidden ? Set(NutrientField.allCases) : []
        try writer.write { db in
            try AppSettings.write(db, key: .nutrientsHidden, value: AppSettings.hiddenNutrientsValue(fields))
        }
    }

    func settings() throws -> AppSettings {
        try reader.read(AppSettings.fetch)
    }

    // MARK: Helpers

    /// A food entry with every value copied from the food.
    static func foodEntry(
        _ food: Food, date: LocalDate, slot: Slot, createdAt: Double, quantity: Double, unit: AmountUnit
    ) -> LogEntry {
        var entry = LogEntry(
            date: date, slot: slot, createdAt: createdAt, kind: .food, foodId: food.id,
            name: food.name, brand: food.brand, source: food.source, barcode: food.barcode,
            cnfId: food.cnfId, basis: food.basis, servingLabel: food.servingLabel,
            kcal: food.kcal, protein: food.protein, fat: food.fat, carbs: food.carbs,
            quantity: quantity, unitCode: unit.code)
        entry.nutrients = food.nutrients
        entry.amountUnit = unit
        return entry
    }

    private static func mealName(_ name: String) throws -> String {
        let trimmed = name.trimmed
        guard !trimmed.isEmpty else { throw AppDatabaseError.nameEmpty }
        return trimmed
    }

    private static func meal(_ db: Database, id: Int64) throws -> Meal {
        guard let meal = try Meal.fetchOne(db, key: id) else { throw AppDatabaseError.notFound }
        return meal
    }

    private static func touchMeal(_ db: Database, id: Int64) throws {
        var meal = try Self.meal(db, id: id)
        meal.updatedAt = Self.now
        try meal.update(db)
    }

    static func mealItems(_ db: Database, mealID: Int64) throws -> [MealItem] {
        try MealItem.filter(Column("meal_id") == mealID).order(Column("sort_order"), Column("id")).fetchAll(db)
    }

    /// The food, when `unit` is one of its `availableUnits`.
    private static func checkedFood(_ db: Database, id: Int64, unit: AmountUnit) throws -> Food {
        guard let food = try Food.fetchOne(db, key: id) else { throw AppDatabaseError.notFound }
        let portions = try Self.portions(db, foodID: id).map(\.value)
        guard AmountMath.availableUnits(basis: food.basis, portions: portions).contains(unit) else {
            throw AppDatabaseError.unitNotAllowed
        }
        return food
    }

    private static func entry(_ db: Database, id: Int64) throws -> LogEntry {
        guard let entry = try LogEntry.fetchOne(db, key: id) else { throw AppDatabaseError.notFound }
        return entry
    }

    private static func portions(_ db: Database, foodID: Int64) throws -> [Portion] {
        try Portion.filter(Column("food_id") == foodID).order(Column("sort_order"), Column("id")).fetchAll(db)
    }

    private static func editUnits(_ db: Database, entry: LogEntry) throws -> [AmountUnit] {
        var units: [AmountUnit] = []
        if entry.basis != .serving {
            units.append(.base)
        }
        if let label = entry.portionLabel, let amount = entry.portionAmount {
            units.append(.portion(label: label, amount: amount))
        }
        if let foodID = entry.foodId,
           let food = try Food.fetchOne(db, key: foodID),
           food.basis == entry.basis,
           food.basis != .serving {
            for portion in try portions(db, foodID: foodID) {
                let unit = AmountUnit.portion(label: portion.label, amount: portion.amount)
                if !units.contains(unit) {
                    units.append(unit)
                }
            }
        }
        if entry.basis == .serving {
            units.append(.serving)
        }
        return units
    }
}
