import Foundation
import GRDB

/// Everyday meals: a list of foods for each meal slot, logged there once a
/// day. A list is a `meal` row with `everyday_slot` set, so its items work
/// like a saved meal's. `everyday_day` holds the dates each list has handled.
extension AppDatabase {
    /// How many days before today are looked at. It limits what a long break,
    /// or a clock that was set wrong, can add or mark as handled.
    static let everydayWindow = 31

    /// Stored in `meal.name`, which can't be NULL. Never shown: screens show
    /// the slot's current name.
    private static let everydayName = "Everyday"

    /// Logs every list for `today`, and for the missed days of the lists that
    /// fill them in, all in one transaction. Run whenever Trim is opened, the
    /// day changes or the data is replaced; a second run on a day adds
    /// nothing, even after the entries were edited or deleted.
    ///
    /// Each day from `everydayWindow` days ago to today is handled once. A
    /// missed day of a list that doesn't fill them in, and any day of a hidden
    /// slot, is only marked. Days before the first handled one, which is when
    /// the list was made, are left alone. So nothing is added when the time
    /// zone moves back over days already handled.
    ///
    /// Days after tomorrow can only be handled by a clock that was set ahead.
    /// They are forgotten, so they are handled when they really come. Tomorrow
    /// is kept, because travelling west can bring it back.
    ///
    /// Unlike `logMeal`, an unavailable item is left out and the others are
    /// logged. So is a food already logged in that slot that day, such as one
    /// copied there ahead of time.
    func addEverydayMeals(today: LocalDate = .today()) throws {
        try writer.write { db in
            let slots = try MealSlots.fetch(db)
            let now = Self.now
            for meal in try Meal.filter(Column("everyday_slot") != nil).fetchAll(db) {
                guard let mealID = meal.id, let slot = meal.everydaySlot else { continue }
                let tomorrow = today.adding(days: 1)
                try db.execute(
                    sql: "DELETE FROM everyday_day WHERE meal_id = ? AND date > ?", arguments: [mealID, tomorrow])
                let handled = try LocalDate.fetchSet(
                    db, sql: "SELECT date FROM everyday_day WHERE meal_id = ?", arguments: [mealID])
                guard let first = handled.min() else {
                    // Made while the clock was ahead: it starts tomorrow, like a new list.
                    try Self.markHandled(db, mealID: mealID, date: today)
                    continue
                }
                let days = (0...Self.everydayWindow).reversed()
                    .map { today.adding(days: -$0) }
                    .filter { $0 > first && !handled.contains($0) }
                guard !days.isEmpty else { continue }

                let isHidden = slots.slot(slot)?.hidden ?? true
                let items = isHidden ? [] : try MealDetail.fetch(db, meal: meal).items
                for day in days {
                    if day == today || meal.fillsMissedDays {
                        try Self.logEveryday(db, items: items, date: day, slot: slot, createdAt: now)
                    }
                    try Self.markHandled(db, mealID: mealID, date: day)
                }
            }
        }
    }

    private static func logEveryday(
        _ db: Database, items: [MealItemDetail], date: LocalDate, slot: Slot, createdAt: Double
    ) throws {
        // Read before adding, so a food that is in the list twice is added twice.
        let logged = try Int64.fetchSet(
            db, sql: "SELECT food_id FROM log_entry WHERE date = ? AND slot = ? AND food_id IS NOT NULL",
            arguments: [date, slot.rawValue])
        for detail in items where !logged.contains(detail.item.foodId) {
            guard let unit = detail.unit else { continue }
            var entry = foodEntry(
                detail.food, date: date, slot: slot, createdAt: createdAt, quantity: detail.item.quantity, unit: unit)
            try entry.insert(db)
        }
    }

    private static func markHandled(_ db: Database, mealID: Int64, date: LocalDate) throws {
        try db.execute(
            sql: "INSERT OR IGNORE INTO everyday_day (meal_id, date) VALUES (?, ?)", arguments: [mealID, date])
    }

    // MARK: Editing the lists

    /// Makes a slot's logged foods its everyday list, replacing the one it
    /// has, and returns how many entries and drinks it skipped. It holds what
    /// `saveSlotAsMeal` does, and throws `nothingToSave` in the same cases,
    /// leaving the old list. The switch and the handled days are kept.
    @discardableResult
    func saveSlotAsEveryday(date: LocalDate, slot: Slot, today: LocalDate = .today()) throws -> Int {
        try writer.write { db in
            let (items, skipped) = try Self.slotItems(db, date: date, slot: slot)
            let mealID = try Self.everydayMealID(db, slot: slot, today: today)
            try MealItem.filter(Column("meal_id") == mealID).deleteAll(db)
            for var item in items {
                item.mealId = mealID
                try item.insert(db)
            }
            return skipped
        }
    }

    /// The `meal` ID of a slot's everyday list, for adding foods to it. Makes
    /// an empty list when it has none.
    func everydayMealID(slot: Slot, today: LocalDate = .today()) throws -> Int64 {
        try writer.write { db in try Self.everydayMealID(db, slot: slot, today: today) }
    }

    /// Marks today as handled, so a new or changed list starts tomorrow.
    private static func everydayMealID(_ db: Database, slot: Slot, today: LocalDate) throws -> Int64 {
        let mealID: Int64
        if let id = try Meal.filter(Column("everyday_slot") == slot.rawValue).fetchOne(db)?.id {
            mealID = id
        } else {
            var meal = Meal(name: everydayName, createdAt: now, updatedAt: now, everydaySlot: slot)
            try meal.insert(db)
            mealID = meal.id!
        }
        try markHandled(db, mealID: mealID, date: today)
        return mealID
    }

    /// Whether a slot's list is also added to days Trim wasn't opened.
    func setFillsMissedDays(_ fills: Bool, slot: Slot, today: LocalDate = .today()) throws {
        try writer.write { db in
            let mealID = try Self.everydayMealID(db, slot: slot, today: today)
            try db.execute(sql: "UPDATE meal SET fills_missed_days = ? WHERE id = ?", arguments: [fills, mealID])
        }
    }

    // MARK: Reading

    /// Whether a slot has an everyday list with foods in it.
    func hasEverydayMeal(slot: Slot) throws -> Bool {
        try reader.read { db in try Self.hasEverydayMeal(db, slot: slot) }
    }

    static func hasEverydayMeal(_ db: Database, slot: Slot) throws -> Bool {
        try Bool.fetchOne(db, sql: """
            SELECT EXISTS (
                SELECT 1 FROM meal JOIN meal_item ON meal_item.meal_id = meal.id
                WHERE meal.everyday_slot = ?)
            """, arguments: [slot.rawValue]) ?? false
    }

    /// Whether any everyday list has this food.
    func isInEverydayMeal(foodID: Int64) throws -> Bool {
        try reader.read { db in
            try Bool.fetchOne(db, sql: """
                SELECT EXISTS (
                    SELECT 1 FROM meal JOIN meal_item ON meal_item.meal_id = meal.id
                    WHERE meal.everyday_slot IS NOT NULL AND meal_item.food_id = ?)
                """, arguments: [foodID]) ?? false
        }
    }
}
