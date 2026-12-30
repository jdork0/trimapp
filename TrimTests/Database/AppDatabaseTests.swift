import GRDB
import XCTest
@testable import Trim

final class AppDatabaseTests: XCTestCase {
    private var db: AppDatabase!
    private let day = LocalDate(year: 2026, month: 12, day: 7)

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
    }

    // MARK: Fixtures

    private func appleDraft(kcal: Double = 52) -> FoodDraft {
        FoodDraft(
            name: "Apple", brand: "Orchard", source: .cnf, barcode: nil, cnfID: 1001, basis: .g,
            servingLabel: nil, per100OrServing: Nutrients(kcal: kcal, protein: 0.3, fat: 0.2, carbs: nil),
            portions: [PortionValue(label: "1 medium", amount: 182), PortionValue(label: "1 cup", amount: 125)])
    }

    private func barDraft() -> FoodDraft {
        FoodDraft(
            name: "Granola bar", brand: nil, source: .manual, barcode: "0012345678905", cnfID: nil,
            basis: .serving, servingLabel: "1 bar", per100OrServing: Nutrients(kcal: 190, protein: 4, fat: 7, carbs: 29))
    }

    private func entry(_ id: Int64) throws -> LogEntry {
        try XCTUnwrap(db.reader.read { try LogEntry.fetchOne($0, key: id) })
    }

    // MARK: Tests

    func testEditingAnEntryCanChangeItsMealInTheSameWrite() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let logged = try db.logFood(
            foodID: food.id!, date: day, slot: .breakfast, quantity: 1,
            unit: .portion(label: "1 medium", amount: 182))
        try db.updateEntry(id: logged.id!, quantity: 2, unit: .portion(label: "1 medium", amount: 182), slot: .snacks)
        let stored = try entry(logged.id!)
        XCTAssertEqual(stored.slot, .snacks)
        XCTAssertEqual(stored.quantity, 2)
        XCTAssertEqual(stored.createdAt, logged.createdAt)

        // A unit that isn't allowed changes nothing, the meal included.
        XCTAssertThrowsError(try db.updateEntry(id: logged.id!, quantity: 1, unit: .serving, slot: .lunch))
        XCTAssertEqual(try entry(logged.id!).slot, .snacks)

        let quick = try db.quickAdd(kcal: 200, date: day, slot: .lunch)
        try db.updateQuickAdd(id: quick.id!, kcal: 250, slot: .dinner)
        XCTAssertEqual(try entry(quick.id!).slot, .dinner)
        XCTAssertEqual(try entry(quick.id!).kcal, 250)
    }

    func testMoveEntryChangesOnlyTheSlot() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let breakfast = try db.logFood(
            foodID: food.id!, date: day, slot: .breakfast, quantity: 1,
            unit: .portion(label: "1 medium", amount: 182))
        let lunch = try db.quickAdd(kcal: 300, date: day, slot: .lunch)

        try db.moveEntry(id: breakfast.id!, to: .lunch)

        var expected = breakfast
        expected.slot = .lunch
        XCTAssertEqual(try entry(breakfast.id!), expected)
        let lunchIDs = try db.reader.read { db in
            try LogEntry.filter(Column("date") == self.day && Column("slot") == Slot.lunch.rawValue)
                .order(Column("created_at"), Column("id")).fetchAll(db).map(\.id)
        }
        XCTAssertEqual(lunchIDs, [breakfast.id, lunch.id], "kept its logged time")
        XCTAssertEqual(try db.lastUse(foodID: food.id!)?.quantity, 1)

        try db.moveEntry(id: breakfast.id!, to: .lunch)
        XCTAssertEqual(try entry(breakfast.id!), expected, "moving to the same slot changes nothing")
    }

    func testLogFoodCopiesEveryField() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let logged = try db.logFood(
            foodID: food.id!, date: day, slot: .lunch, quantity: 2,
            unit: .portion(label: "1 medium", amount: 182))

        let stored = try entry(logged.id!)
        XCTAssertEqual(stored.date, day)
        XCTAssertEqual(stored.slot, .lunch)
        XCTAssertEqual(stored.kind, .food)
        XCTAssertEqual(stored.foodId, food.id)
        XCTAssertEqual(stored.name, "Apple")
        XCTAssertEqual(stored.brand, "Orchard")
        XCTAssertEqual(stored.source, .cnf)
        XCTAssertNil(stored.barcode)
        XCTAssertEqual(stored.cnfId, 1001)
        XCTAssertEqual(stored.basis, .g)
        XCTAssertNil(stored.servingLabel)
        XCTAssertEqual(stored.nutrients, Nutrients(kcal: 52, protein: 0.3, fat: 0.2, carbs: nil))
        XCTAssertEqual(stored.portionLabel, "1 medium")
        XCTAssertEqual(stored.portionAmount, 182)
        XCTAssertEqual(stored.quantity, 2)
        XCTAssertEqual(stored.unitCode, "portion")
        XCTAssertEqual(stored.totals.kcal, 52 * 3.64, accuracy: 1e-9)
    }

    func testLogFoodRejectsUnitNotAvailable() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        XCTAssertThrowsError(try db.logFood(foodID: food.id!, date: day, slot: .lunch, quantity: 1, unit: .serving)) {
            XCTAssertEqual($0 as? AppDatabaseError, .unitNotAllowed)
        }
    }

    func testEditingFoodLeavesPastEntriesUnchanged() throws {
        let food = try db.saveFood(appleDraft(kcal: 52), id: nil)
        let logged = try db.logFood(foodID: food.id!, date: day, slot: .snacks, quantity: 100, unit: .base)

        var edited = appleDraft(kcal: 60)
        edited.name = "Apple, red"
        try db.saveFood(edited, id: food.id)

        let stored = try entry(logged.id!)
        XCTAssertEqual(stored.kcal, 52)
        XCTAssertEqual(stored.name, "Apple")
    }

    func testDeletingFoodKeepsEntriesWithNullFoodID() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let logged = try db.logFood(foodID: food.id!, date: day, slot: .snacks, quantity: 100, unit: .base)

        try db.deleteFood(id: food.id!)

        let stored = try entry(logged.id!)
        XCTAssertNil(stored.foodId)
        XCTAssertEqual(stored.name, "Apple")
        XCTAssertEqual(try db.portions(foodID: food.id!), [])
    }

    func testEditUnitsIncludesCurrentPortionsWhenBasisMatches() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let logged = try db.logFood(
            foodID: food.id!, date: day, slot: .snacks, quantity: 1, unit: .portion(label: "1 medium", amount: 182))

        var edited = appleDraft()
        edited.portions = [PortionValue(label: "1 large", amount: 223), PortionValue(label: "1 medium", amount: 182)]
        try db.saveFood(edited, id: food.id)

        XCTAssertEqual(try db.editUnits(entryID: logged.id!), [
            .base,
            .portion(label: "1 medium", amount: 182),
            .portion(label: "1 large", amount: 223),
        ])
    }

    func testEditUnitsLeavesOutPortionsWhenFoodDeleted() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let logged = try db.logFood(
            foodID: food.id!, date: day, slot: .snacks, quantity: 1, unit: .portion(label: "1 medium", amount: 182))
        try db.deleteFood(id: food.id!)

        XCTAssertEqual(try db.editUnits(entryID: logged.id!), [.base, .portion(label: "1 medium", amount: 182)])
    }

    func testEditUnitsLeavesOutPortionsWhenBasisDiffers() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let logged = try db.logFood(foodID: food.id!, date: day, slot: .snacks, quantity: 150, unit: .base)

        var perServing = appleDraft()
        perServing.basis = .serving
        perServing.servingLabel = "1 apple"
        perServing.portions = []
        try db.saveFood(perServing, id: food.id)

        XCTAssertEqual(try db.editUnits(entryID: logged.id!), [.base])
    }

    func testUpdateEntryWithSavedPortionKeepsNutrients() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let logged = try db.logFood(foodID: food.id!, date: day, slot: .snacks, quantity: 150, unit: .base)

        try db.updateEntry(id: logged.id!, quantity: 2, unit: .portion(label: "1 cup", amount: 125))

        let stored = try entry(logged.id!)
        XCTAssertEqual(stored.quantity, 2)
        XCTAssertEqual(stored.unitCode, "portion")
        XCTAssertEqual(stored.portionLabel, "1 cup")
        XCTAssertEqual(stored.portionAmount, 125)
        XCTAssertEqual(stored.nutrients, logged.nutrients)
    }

    func testUpdateEntryRejectsUnitNotInEditUnits() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let logged = try db.logFood(foodID: food.id!, date: day, slot: .snacks, quantity: 150, unit: .base)

        XCTAssertThrowsError(try db.updateEntry(id: logged.id!, quantity: 1, unit: .portion(label: "1 slice", amount: 20))) {
            XCTAssertEqual($0 as? AppDatabaseError, .unitNotAllowed)
        }
        XCTAssertThrowsError(try db.updateEntry(id: logged.id!, quantity: 1, unit: .serving))
    }

    func testQuickAddCreatesNoFoodAndStoresFixedFields() throws {
        let quick = try db.quickAdd(kcal: 250, date: day, slot: .dinner)

        let stored = try entry(quick.id!)
        XCTAssertEqual(stored.kind, .quick)
        XCTAssertEqual(stored.name, "Quick add")
        XCTAssertNil(stored.foodId)
        XCTAssertNil(stored.source)
        XCTAssertEqual(stored.basis, .serving)
        XCTAssertEqual(stored.unitCode, "serving")
        XCTAssertEqual(stored.quantity, 1)
        XCTAssertNil(stored.servingLabel)
        XCTAssertEqual(stored.nutrients, Nutrients(kcal: 250, protein: 0, fat: 0, carbs: 0))
        XCTAssertEqual(try db.reader.read { try Food.fetchCount($0) }, 0)
    }

    func testUpdateQuickAddChangesOnlyKcal() throws {
        let quick = try db.quickAdd(kcal: 250, date: day, slot: .dinner)
        try db.updateQuickAdd(id: quick.id!, kcal: 300)

        var expected = quick
        expected.kcal = 300
        XCTAssertEqual(try entry(quick.id!), expected)
    }

    func testUpdateQuickAddThrowsForFoodEntry() throws {
        let food = try db.saveFood(barDraft(), id: nil)
        let logged = try db.logFood(foodID: food.id!, date: day, slot: .snacks, quantity: 1, unit: .serving)

        XCTAssertThrowsError(try db.updateQuickAdd(id: logged.id!, kcal: 10)) {
            XCTAssertEqual($0 as? AppDatabaseError, .notQuickAdd)
        }
    }

    func testApplyCurrentFoodValuesUpdatesOneEntry() throws {
        let food = try db.saveFood(appleDraft(kcal: 52), id: nil)
        let first = try db.logFood(
            foodID: food.id!, date: day, slot: .snacks, quantity: 2, unit: .portion(label: "1 medium", amount: 182))
        let second = try db.logFood(foodID: food.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
        try db.saveFood(appleDraft(kcal: 59), id: food.id)

        try db.applyCurrentFoodValues(entryID: first.id!)

        let updated = try entry(first.id!)
        XCTAssertEqual(updated.kcal, 59)
        XCTAssertEqual(updated.quantity, 2)
        XCTAssertEqual(updated.portionLabel, "1 medium")
        XCTAssertEqual(updated.createdAt, first.createdAt)
        XCTAssertEqual(try entry(second.id!).kcal, 52)
    }

    func testApplyCurrentFoodValuesThrowsWhenFoodDeletedOrBasisDiffers() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let appleEntry = try db.logFood(foodID: apple.id!, date: day, slot: .snacks, quantity: 100, unit: .base)
        var perServing = appleDraft()
        perServing.basis = .serving
        perServing.servingLabel = "1 apple"
        try db.saveFood(perServing, id: apple.id)
        XCTAssertThrowsError(try db.applyCurrentFoodValues(entryID: appleEntry.id!)) {
            XCTAssertEqual($0 as? AppDatabaseError, .basisDiffers)
        }

        let bar = try db.saveFood(barDraft(), id: nil)
        let barEntry = try db.logFood(foodID: bar.id!, date: day, slot: .snacks, quantity: 1, unit: .serving)
        try db.deleteFood(id: bar.id!)
        XCTAssertThrowsError(try db.applyCurrentFoodValues(entryID: barEntry.id!)) {
            XCTAssertEqual($0 as? AppDatabaseError, .foodDeleted)
        }
    }

    func testApplyToAllIsOneWrite() throws {
        let apple = try db.saveFood(appleDraft(kcal: 52), id: nil)
        let a1 = try db.logFood(foodID: apple.id!, date: day, slot: .snacks, quantity: 100, unit: .base)
        let a2 = try db.logFood(foodID: apple.id!, date: day, slot: .lunch, quantity: 50, unit: .base)
        try db.saveFood(appleDraft(kcal: 59), id: apple.id)

        try db.applyCurrentFoodValues(entryIDs: [a1.id!, a2.id!])
        XCTAssertEqual(try entry(a1.id!).kcal, 59)
        XCTAssertEqual(try entry(a2.id!).kcal, 59)

        // One entry of a deleted food makes the whole call change nothing.
        try db.saveFood(appleDraft(kcal: 70), id: apple.id)
        let bar = try db.saveFood(barDraft(), id: nil)
        let barEntry = try db.logFood(foodID: bar.id!, date: day, slot: .snacks, quantity: 1, unit: .serving)
        try db.deleteFood(id: bar.id!)
        XCTAssertThrowsError(try db.applyCurrentFoodValues(entryIDs: [a1.id!, barEntry.id!, a2.id!]))
        XCTAssertEqual(try entry(a1.id!).kcal, 59)
        XCTAssertEqual(try entry(a2.id!).kcal, 59)
    }

    func testOlderEntryIDsListsOnlyEntriesWithChangedValues() throws {
        let apple = try db.saveFood(appleDraft(kcal: 52), id: nil)
        XCTAssertEqual(try db.olderEntryIDs(foodID: apple.id!), [])
        let a1 = try db.logFood(foodID: apple.id!, date: day, slot: .snacks, quantity: 100, unit: .base)
        XCTAssertEqual(try db.olderEntryIDs(foodID: apple.id!), [])

        try db.saveFood(appleDraft(kcal: 59), id: apple.id)
        XCTAssertEqual(try db.olderEntryIDs(foodID: apple.id!), [a1.id!])

        try db.applyCurrentFoodValues(entryIDs: [a1.id!])
        XCTAssertEqual(try db.olderEntryIDs(foodID: apple.id!), [])
    }

    func testCopySlotCopiesStoredValuesInOrderWithOneCreatedAt() throws {
        let apple = try db.saveFood(appleDraft(kcal: 52), id: nil)
        let bar = try db.saveFood(barDraft(), id: nil)
        try db.logFood(foodID: apple.id!, date: day, slot: .breakfast, quantity: 100, unit: .base)
        try db.logFood(foodID: bar.id!, date: day, slot: .breakfast, quantity: 1, unit: .serving)
        try db.quickAdd(kcal: 80, date: day, slot: .breakfast)
        try db.saveFood(appleDraft(kcal: 99), id: apple.id)

        let tomorrow = day.adding(days: 1)
        XCTAssertEqual(try db.copySlot(from: (day, .breakfast), to: (tomorrow, .lunch)), 3)

        let copies = try db.reader.read {
            try LogEntry.filter(Column("date") == tomorrow).order(Column("created_at"), Column("id")).fetchAll($0)
        }
        XCTAssertEqual(copies.map(\.name), ["Apple", "Granola bar", "Quick add"])
        XCTAssertEqual(copies.map(\.slot), [.lunch, .lunch, .lunch])
        XCTAssertEqual(copies[0].kcal, 52)
        XCTAssertEqual(Set(copies.map(\.createdAt)).count, 1)
    }

    func testCopySlotCopiesDrinks() throws {
        try db.quickAdd(kcal: 80, date: day, slot: .dinner)
        let beer = try db.addDrink(
            date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 2, slot: .dinner)
        let wine = try db.addDrink(
            date: day, type: .wine, subtype: "red", abv: 12, volume: 142, count: 1, slot: .dinner)
        try db.addDrink(date: day, type: .spirit, subtype: "straight", abv: 40, volume: 43, count: 1)

        let tomorrow = day.adding(days: 1)
        XCTAssertEqual(try db.copySlot(from: (day, .dinner), to: (tomorrow, .lunch)), 3)
        let drinks = try db.reader.read {
            try DrinkEntry.filter(Column("date") == tomorrow).order(Column("created_at"), Column("id")).fetchAll($0)
        }
        XCTAssertEqual(drinks.map(\.subtype), ["regular", "red"])
        XCTAssertEqual(drinks.map(\.slot), [.lunch, .lunch])
        XCTAssertEqual(drinks.map(\.kcal), [beer.kcal, wine.kcal])
        XCTAssertEqual(drinks.map(\.carbs), [beer.carbs, wine.carbs])
        XCTAssertEqual(drinks.map(\.count), [2, 1])
        let entry = try XCTUnwrap(db.reader.read { try LogEntry.filter(Column("date") == tomorrow).fetchOne($0) })
        XCTAssertEqual(Set(drinks.map(\.createdAt) + [entry.createdAt]).count, 1)

        // A slot with only drinks copies too.
        let cooler = try db.addDrink(
            date: day, type: .cider, subtype: "cooler", abv: 5, volume: 341, count: 1, slot: .snacks)
        XCTAssertEqual(try db.copySlot(from: (day, .snacks), to: (tomorrow, .snacks)), 1)
        let copied = try db.reader.read {
            try DrinkEntry.filter(Column("date") == tomorrow && Column("slot") == Slot.snacks.rawValue).fetchAll($0)
        }
        XCTAssertEqual(copied.map(\.subtype), ["cooler"])
        XCTAssertEqual(copied.map(\.title), ["Cooler"])
        XCTAssertEqual(copied.map(\.slot), [.snacks])
        XCTAssertEqual(copied.map(\.kcal), [cooler.kcal])
    }

    func testCopySlotCopiesOnlyTheChosenItems() throws {
        let first = try db.quickAdd(kcal: 80, date: day, slot: .dinner)
        try db.quickAdd(kcal: 90, date: day, slot: .dinner)
        let third = try db.quickAdd(kcal: 100, date: day, slot: .dinner)
        let elsewhere = try db.quickAdd(kcal: 500, date: day, slot: .lunch)
        let beer = try db.addDrink(
            date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .dinner)
        try db.addDrink(date: day, type: .wine, subtype: "red", abv: 12, volume: 142, count: 1, slot: .dinner)
        // The first entry and the beer have the same id, in separate tables.
        XCTAssertEqual(first.id, beer.id)

        func copied(_ items: Set<SlotItemID>, to date: LocalDate) throws -> (count: Int, kcal: [Double], drinks: [String]) {
            let count = try db.copySlot(from: (day, .dinner), to: (date, .dinner), only: items)
            return try db.reader.read { db in
                let onDate = Column("date") == date
                return (
                    count,
                    try LogEntry.filter(onDate).order(Column("created_at"), Column("id")).fetchAll(db).map(\.kcal),
                    try DrinkEntry.filter(onDate).order(Column("created_at"), Column("id")).fetchAll(db).map(\.subtype))
            }
        }

        let entries = try copied([.entry(third.id!), .entry(first.id!)], to: day.adding(days: 1))
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.kcal, [80, 100], "In the source order")
        XCTAssertEqual(entries.drinks, [], "Not the beer, which has the first entry's id")

        let drink = try copied([.drink(beer.id!)], to: day.adding(days: 2))
        XCTAssertEqual(drink.count, 1)
        XCTAssertEqual(drink.kcal, [])
        XCTAssertEqual(drink.drinks, ["regular"])

        let outside = try copied([.entry(elsewhere.id!)], to: day.adding(days: 3))
        XCTAssertEqual(outside.count, 0, "Not in the source slot")
        XCTAssertEqual(outside.kcal, [])

        let none = try copied([], to: day.adding(days: 4))
        XCTAssertEqual(none.count, 0)
        XCTAssertEqual(none.kcal, [])
        XCTAssertEqual(none.drinks, [])
    }

    func testCopySlotOntoItselfThrows() {
        XCTAssertThrowsError(try db.copySlot(from: (day, .lunch), to: (day, .lunch))) {
            XCTAssertEqual($0 as? AppDatabaseError, .sameSlot)
        }
    }

    func testDuplicateBarcodeOrCNFIDThrowsWithExistingID() throws {
        let bar = try db.saveFood(barDraft(), id: nil)
        var other = barDraft()
        other.name = "Another bar"
        XCTAssertThrowsError(try db.saveFood(other, id: nil)) {
            XCTAssertEqual($0 as? AppDatabaseError, .duplicate(existingID: bar.id!))
        }

        let apple = try db.saveFood(appleDraft(), id: nil)
        XCTAssertThrowsError(try db.saveFood(appleDraft(), id: nil)) {
            XCTAssertEqual($0 as? AppDatabaseError, .duplicate(existingID: apple.id!))
        }

        // Saving a food over itself is not a duplicate.
        XCTAssertNoThrow(try db.saveFood(barDraft(), id: bar.id))
    }

    func testLastUseReturnsNewestEntry() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        XCTAssertNil(try db.lastUse(foodID: apple.id!))
        try db.logFood(foodID: apple.id!, date: day, slot: .snacks, quantity: 150, unit: .base)
        try db.logFood(foodID: apple.id!, date: day.adding(days: -3), slot: .snacks, quantity: 2, unit: .portion(label: "1 cup", amount: 125))

        let lastUse = try XCTUnwrap(db.lastUse(foodID: apple.id!))
        XCTAssertEqual(lastUse.quantity, 2)
        XCTAssertEqual(lastUse.unit, .portion(label: "1 cup", amount: 125))
    }

    func testSaveFoodStoresPortionsInOrder() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        XCTAssertEqual(try db.portions(foodID: apple.id!).map(\.value), appleDraft().portions)
        XCTAssertEqual(try db.food(cnfID: 1001)?.id, apple.id)
        let bar = try db.saveFood(barDraft(), id: nil)
        XCTAssertEqual(try db.food(barcode: "0012345678905")?.id, bar.id)
    }

    // MARK: Drinks

    private func drink(_ id: Int64) throws -> DrinkEntry {
        try XCTUnwrap(db.reader.read { try DrinkEntry.fetchOne($0, key: id) })
    }

    func testAddDrinkStoresEstimate() throws {
        let added = try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 2)
        let stored = try drink(added.id!)
        let expected = DrinkMath.estimate(
            subtype: try XCTUnwrap(DrinkSubtype.find(type: .beer, code: "regular")), abv: 5, volume: 341, count: 2)
        XCTAssertEqual(stored.kcal, expected.kcal, accuracy: 1e-9)
        XCTAssertEqual(stored.carbs, expected.carbs, accuracy: 1e-9)
        XCTAssertEqual(stored.count, 2)
        XCTAssertEqual(stored.standardDrinks, 2, accuracy: 0.001)
        XCTAssertNil(stored.slot)
    }

    func testDrinkSlotIsStoredChangedAndCleared() throws {
        let added = try db.addDrink(
            date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .dinner)
        XCTAssertEqual(try drink(added.id!).slot, .dinner)
        try db.updateDrink(id: added.id!, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .lunch)
        XCTAssertEqual(try drink(added.id!).slot, .lunch)
        try db.updateDrink(id: added.id!, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: nil)
        XCTAssertNil(try drink(added.id!).slot)
    }

    func testUpdateDrinkWorksValuesOutAgainAndKeepsCreatedAt() throws {
        let added = try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        try db.updateDrink(id: added.id!, type: .spirit, subtype: "straight", abv: 40, volume: 43, count: 3, slot: nil)
        let stored = try drink(added.id!)
        XCTAssertEqual(stored.type, .spirit)
        XCTAssertEqual(stored.subtype, "straight")
        XCTAssertEqual(stored.carbs, 0)
        XCTAssertEqual(stored.kcal, 3 * 43 * 0.4 * 0.789 * 7, accuracy: 1e-9)
        XCTAssertEqual(stored.createdAt, added.createdAt)
        XCTAssertEqual(stored.date, day)
    }

    func testDeleteDrink() throws {
        let added = try db.addDrink(date: day, type: .wine, subtype: "red", abv: 12, volume: 142, count: 1)
        try db.deleteDrink(id: added.id!)
        XCTAssertNil(try db.reader.read { try DrinkEntry.fetchOne($0, key: added.id!) })
    }

    func testDrinkLimitsThrow() {
        XCTAssertThrowsError(try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 100, volume: 341, count: 1)) {
            XCTAssertEqual($0 as? AppDatabaseError, .abvOutOfRange)
        }
        XCTAssertThrowsError(try db.addDrink(date: day, type: .beer, subtype: "regular", abv: -1, volume: 341, count: 1)) {
            XCTAssertEqual($0 as? AppDatabaseError, .abvOutOfRange)
        }
        XCTAssertThrowsError(try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 0, count: 1)) {
            XCTAssertEqual($0 as? AppDatabaseError, .quantityNotPositive)
        }
        XCTAssertThrowsError(try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 0)) {
            XCTAssertEqual($0 as? AppDatabaseError, .countNotPositive)
        }
        XCTAssertNoThrow(try db.addDrink(date: day, type: .beer, subtype: "non_alcoholic", abv: 0, volume: 341, count: 1))
    }

    func testAddSeltzer() throws {
        let added = try db.addDrink(date: day, type: .seltzer, subtype: "hard_seltzer", abv: 5, volume: 355, count: 2)
        let stored = try drink(added.id!)
        XCTAssertEqual(stored.type, .seltzer)
        XCTAssertEqual(stored.kcal, 2 * 106.55325, accuracy: 1e-6)
        XCTAssertEqual(stored.title, "Seltzer")
    }

    func testAddCustomDrinkStoresTheTypedCalories() throws {
        let added = try db.addDrink(
            date: day, type: .custom, subtype: "custom", abv: 7, volume: 473, count: 2, customKcal: 210.5)
        let stored = try drink(added.id!)
        XCTAssertEqual(stored.type, .custom)
        XCTAssertEqual(stored.kcal, 421)
        XCTAssertEqual(stored.carbs, (421 - 2 * 473 * 0.07 * 0.789 * 7) / 4, accuracy: 1e-9)
        XCTAssertEqual(stored.standardDrinks, 2 * 473 * 0.07 / 17.05, accuracy: 1e-9)
        XCTAssertEqual(stored.title, "Custom")
    }

    func testCustomDrinkNeedsValidCalories() throws {
        for kcal in [nil, -1, .infinity, .nan] as [Double?] {
            XCTAssertThrowsError(try db.addDrink(
                date: day, type: .custom, subtype: "custom", abv: 5, volume: 355, count: 1, customKcal: kcal)) {
                XCTAssertEqual($0 as? AppDatabaseError, .drinkKcalInvalid)
            }
        }
        let zero = try db.addDrink(
            date: day, type: .custom, subtype: "custom", abv: 0, volume: 355, count: 1, customKcal: 0)
        XCTAssertEqual(zero.kcal, 0)
    }

    func testChangingToAndFromCustomWorksValuesOutAgain() throws {
        let added = try db.addDrink(date: day, type: .spirit, subtype: "straight", abv: 40, volume: 43, count: 1)
        try db.updateDrink(
            id: added.id!, type: .custom, subtype: "custom", abv: 5, volume: 355, count: 1, slot: nil, customKcal: 150)
        XCTAssertEqual(try drink(added.id!).kcal, 150)
        XCTAssertGreaterThan(try drink(added.id!).carbs, 0)
        XCTAssertThrowsError(try db.updateDrink(
            id: added.id!, type: .custom, subtype: "custom", abv: 5, volume: 355, count: 1, slot: nil)) {
            XCTAssertEqual($0 as? AppDatabaseError, .drinkKcalInvalid)
        }
        XCTAssertEqual(try drink(added.id!).kcal, 150, "a refused change keeps the drink")
        // Calories passed for another type are ignored.
        try db.updateDrink(
            id: added.id!, type: .spirit, subtype: "straight", abv: 40, volume: 43, count: 1, slot: nil, customKcal: 999)
        XCTAssertEqual(try drink(added.id!), added)
    }

    func testUnknownSubtypeOfATypeWithOneSubtypeShowsInTheTitle() throws {
        var entry = try db.addDrink(date: day, type: .seltzer, subtype: "hard_seltzer", abv: 5, volume: 355, count: 1)
        entry.subtype = "flavoured"
        XCTAssertEqual(entry.title, "Seltzer · flavoured")
    }

    /// v14 rebuilds `drink_entry` to accept the new types.
    func testV14KeepsEveryDrink() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v13")
        try queue.write {
            try $0.execute(sql: """
                INSERT INTO drink_entry (id, date, created_at, type, subtype, abv, volume_ml, count, kcal, carbs, slot)
                    VALUES (3, '2026-12-07', 6.5, 'beer', 'regular', 5, 341, 2, 286.5, 24.5, 'dinner'),
                           (8, '2026-12-08', 7, 'cider', 'from_the_future', 4.5, 355, 1, 150, 12, NULL);
                """)
        }
        func rows() throws -> [Row] {
            try queue.read { try Row.fetchAll($0, sql: "SELECT * FROM drink_entry ORDER BY id") }
        }
        let seltzer = """
            INSERT INTO drink_entry (date, created_at, type, subtype, abv, volume_ml, count, kcal, carbs)
            VALUES ('2026-12-08', 8, 'seltzer', 'hard_seltzer', 5, 355, 1, 107, 2)
            """
        let before = try rows()
        XCTAssertEqual(before.count, 2)
        XCTAssertThrowsError(try queue.write { try $0.execute(sql: seltzer) })

        try Migrations.migrator.migrate(queue)
        XCTAssertEqual(try rows(), before)
        try queue.write { db in
            XCTAssertEqual(try db.indexes(on: "drink_entry").map(\.columns), [["date", "created_at"]])
            XCTAssertEqual(try db.foreignKeys(on: "drink_entry").map(\.destinationTable), ["meal_slot"])
            try db.execute(sql: seltzer)
            XCTAssertThrowsError(try db.execute(sql: "UPDATE drink_entry SET type = 'mead'"))
            XCTAssertThrowsError(try db.execute(sql: "UPDATE drink_entry SET slot = 'missing'"))
        }
    }

    func testSubtypeOfAnotherTypeIsRejected() {
        XCTAssertThrowsError(try db.addDrink(date: day, type: .wine, subtype: "liqueur", abv: 25, volume: 43, count: 1)) {
            XCTAssertEqual($0 as? AppDatabaseError, .drinkSubtypeUnknown)
        }
    }

    /// A backup from a newer build may hold a sub-type this build doesn't
    /// know. It is read, but can't be saved again until one is chosen.
    func testUnknownStoredSubtypeCannotBeUpdated() throws {
        try db.writer.write { db in
            try db.execute(sql: """
                INSERT INTO drink_entry (id, date, created_at, type, subtype, abv, volume_ml, count, kcal, carbs)
                VALUES (1, ?, 0, 'beer', 'sour', 6, 355, 1, 170, 12)
                """, arguments: [day])
        }
        let stored = try drink(1)
        XCTAssertNil(stored.catalogSubtype)
        XCTAssertEqual(stored.title, "Beer · sour")
        XCTAssertThrowsError(try db.updateDrink(id: 1, type: .beer, subtype: "sour", abv: 6, volume: 355, count: 2, slot: nil)) {
            XCTAssertEqual($0 as? AppDatabaseError, .drinkSubtypeUnknown)
        }
        XCTAssertEqual(try drink(1).kcal, 170, "the stored values are kept")
    }

    func testAlcoholSettingRoundTrip() throws {
        XCTAssertFalse(try db.settings().alcoholEnabled)
        try db.setAlcoholEnabled(true)
        XCTAssertTrue(try db.settings().alcoholEnabled)
        try db.setAlcoholEnabled(false)
        XCTAssertFalse(try db.settings().alcoholEnabled)
    }

    /// v3 rebuilds `setting` to allow `alcohol_enabled`; the rows already
    /// there are copied across.
    func testV3KeepsExistingSettings() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v2")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO setting (key, value) VALUES ('goal_kcal', '1700'), ('exercise_mode', 'tracked_only')")
        }
        try Migrations.migrator.migrate(queue)
        let settings = try queue.read(AppSettings.fetch)
        XCTAssertEqual(settings, AppSettings(goalKcal: 1700, exerciseMode: .trackedOnly, alcoholEnabled: false))
        try queue.write { try AppSettings.write($0, key: .alcoholEnabled, value: "1") }
        XCTAssertTrue(try queue.read(AppSettings.fetch).alcoholEnabled)
    }

    /// The database itself refuses values outside the limits, not only
    /// `AppDatabase`'s checks. v3 is frozen once its fixture is saved, so a
    /// wrong CHECK would stay for good.
    func testV3ChecksRefuseBadRows() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue)
        let bad: [(column: String, value: DatabaseValueConvertible)] = [
            ("abv", 100), ("abv", -1), ("volume_ml", 0), ("count", 0), ("type", "mead"), ("kcal", -1), ("carbs", -1),
        ]
        for (column, value) in bad {
            var row: [String: DatabaseValueConvertible] = [
                "date": "2026-12-07", "created_at": 0, "type": "beer", "subtype": "regular", "abv": 5,
                "volume_ml": 341, "count": 1, "kcal": 143, "carbs": 12,
            ]
            row[column] = value
            let columns = row.keys.sorted()
            XCTAssertThrowsError(try queue.write { db in
                try db.execute(
                    sql: "INSERT INTO drink_entry (\(columns.joined(separator: ", "))) VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))",
                    arguments: StatementArguments(columns.map { row[$0]! }))
            }, "\(column) = \(value)") { error in
                XCTAssertEqual((error as? DatabaseError)?.resultCode, .SQLITE_CONSTRAINT, "\(column)")
            }
        }
    }

    /// The same for v4: a recipe has both a linked food of its own and
    /// servings above 0, and a meal has neither.
    func testV4ChecksRefuseBadRows() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue)
        func insert(foodID: Int64?, servings: Double?) throws {
            try queue.write { db in
                try db.execute(
                    sql: "INSERT INTO meal (name, created_at, updated_at, recipe_food_id, servings) VALUES ('M', 0, 0, ?, ?)",
                    arguments: [foodID, servings])
            }
        }
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO food (id, name, source, basis, kcal, created_at, updated_at)
                VALUES (1, 'A', 'manual', 'serving', 0, 0, 0), (2, 'B', 'manual', 'serving', 0, 0, 0)
                """)
        }
        try insert(foodID: nil, servings: nil)
        try insert(foodID: nil, servings: nil)
        try insert(foodID: 1, servings: 2.5)

        let bad: [(String, Int64?, Double?)] = [
            ("no servings", 2, nil), ("no food", nil, 4), ("0 servings", 2, 0), ("servings below 0", 2, -1),
            ("the first recipe's food", 1, 4), ("a missing food", 99, 4),
        ]
        for (label, foodID, servings) in bad {
            XCTAssertThrowsError(try insert(foodID: foodID, servings: servings), label) {
                XCTAssertEqual(($0 as? DatabaseError)?.resultCode, .SQLITE_CONSTRAINT, label)
            }
        }
        XCTAssertEqual(try queue.read { try Meal.fetchCount($0) }, 3)
    }

    /// v3 to v5 check `setting.key`; v6 drops the check on purpose.
    func testV3SettingKeyCheckSurvivesRebuild() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v2")
        try Migrations.migrator.migrate(queue, upTo: "v5")
        XCTAssertThrowsError(try queue.write { try $0.execute(sql: "INSERT INTO setting (key, value) VALUES ('bogus', '1')") }) {
            XCTAssertEqual(($0 as? DatabaseError)?.resultCode, .SQLITE_CONSTRAINT)
        }
        XCTAssertNoThrow(try queue.write {
            try $0.execute(sql: "INSERT INTO setting (key, value) VALUES ('alcohol_enabled', '1')")
        })
    }

    /// v6 rebuilds `setting` with no CHECK on `key`; every row is kept.
    func testV6KeepsSettingsAndAcceptsAnyKey() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v5")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO setting (key, value) VALUES
                    ('goal_kcal', '1700'), ('exercise_mode', 'off'), ('alcohol_enabled', '1')
                """)
        }
        try Migrations.migrator.migrate(queue)
        XCTAssertEqual(
            try queue.read(AppSettings.fetch),
            AppSettings(goalKcal: 1700, exerciseMode: .off, alcoholEnabled: true, weekStart: .rolling))
        XCTAssertNoThrow(try queue.write {
            try $0.execute(sql: "INSERT INTO setting (key, value) VALUES ('bogus', '1')")
        })
        XCTAssertEqual(try queue.read(AppSettings.fetch).goalKcal, 1700, "an unknown key is ignored")
    }

    func testWeekStartRoundTripsAndDefaultsToRolling() throws {
        XCTAssertEqual(try db.settings().weekStart, .rolling)
        for start in WeekStart.allCases {
            try db.setWeekStart(start)
            XCTAssertEqual(try db.settings().weekStart, start)
        }
        try db.writer.write { try AppSettings.write($0, key: .weekStart, value: "fortnight") }
        XCTAssertEqual(try db.settings().weekStart, .rolling, "an unknown value reads as the default")
    }

    func testSettingsDefaultsAndWrites() throws {
        XCTAssertEqual(try db.settings(), AppSettings(goalKcal: nil, exerciseMode: .addsToBudget))
        try db.setGoal(1850)
        try db.setExerciseMode(.trackedOnly)
        XCTAssertEqual(try db.settings(), AppSettings(goalKcal: 1850, exerciseMode: .trackedOnly))
        try db.setGoal(nil)
        XCTAssertNil(try db.settings().goalKcal)
        XCTAssertThrowsError(try db.setGoal(0))
    }

    // MARK: Macro goals (v15)

    private func macroChanges() throws -> [MacroGoalHistory.Change] {
        try db.reader.read { try MacroGoalHistory.fetch($0).changes }
    }

    func testSetMacroGoals() throws {
        let first = MacroGoals(protein: 30, fat: 30, carbs: 40)
        let second = MacroGoals(protein: 40, fat: 20, carbs: 40)
        try db.setMacroGoals(nil, today: day)
        XCTAssertEqual(try macroChanges(), [], "turning off with none on record writes nothing")

        try db.setMacroGoals(.starting, today: day)
        try db.setMacroGoals(first, today: day)
        try db.setMacroGoals(first, today: day.adding(days: 1))
        XCTAssertEqual(try macroChanges(), [.init(effectiveDate: day, goals: first)], "one row a day, none when unchanged")

        try db.setGoal(1800, today: day.adding(days: 1))
        XCTAssertEqual(try db.settings().macroGoals, first, "the calorie goal leaves the split alone")

        try db.setMacroGoals(second, today: day.adding(days: 2))
        try db.setMacroGoals(nil, today: day.adding(days: 4))
        XCTAssertNil(try db.settings().macroGoals)
        XCTAssertEqual(try macroChanges().count, 3)

        // A clock that moved back: later rows go, even when nothing is written.
        try db.setMacroGoals(second, today: day.adding(days: 3))
        XCTAssertEqual(try macroChanges(), [
            .init(effectiveDate: day, goals: first), .init(effectiveDate: day.adding(days: 2), goals: second),
        ])

        XCTAssertThrowsError(try db.setMacroGoals(MacroGoals(protein: 30, fat: 30, carbs: 39))) {
            XCTAssertEqual($0 as? AppDatabaseError, .macroGoalsInvalid)
        }
        XCTAssertEqual(try macroChanges().count, 2)
    }

    func testTheMacroTableRefusesInvalidSplits() throws {
        for values in ["30, 30, 39", "30, 70, NULL", "NULL, NULL, 100", "110, -10, 0", "33.5, 33.5, 33", "'a', 50, 50"] {
            XCTAssertThrowsError(try db.writer.write {
                try $0.execute(sql: "INSERT INTO macro_goal_change (effective_date, protein, fat, carbs) VALUES ('2026-12-07', \(values))")
            }, values)
        }
        XCTAssertThrowsError(try db.writer.write {
            try $0.execute(sql: "INSERT INTO macro_goal_change (effective_date, protein, fat, carbs) VALUES (NULL, 30, 30, 40)")
        })
        try db.writer.write {
            try $0.execute(sql: "INSERT INTO macro_goal_change (effective_date) VALUES ('2026-12-07')")
        }
        XCTAssertEqual(try macroChanges(), [.init(effectiveDate: day, goals: nil)])
    }

    func testNutrientTargetsSetting() throws {
        XCTAssertFalse(try db.settings().nutrientTargetsEnabled)
        try db.setNutrientTargetsEnabled(true)
        XCTAssertTrue(try db.settings().nutrientTargetsEnabled)
        try db.setNutrientTargetsEnabled(false)
        XCTAssertFalse(try db.settings().nutrientTargetsEnabled)
    }

    // MARK: Goal history (v11)

    private func goalChanges() throws -> [GoalHistory.Change] {
        try db.reader.read { try GoalHistory.fetch($0).changes }
    }

    func testSetGoalAddsOneChangePerDateAndTheLastEditWins() throws {
        let d1 = day
        let d2 = day.adding(days: 3)
        try db.setGoal(2200, today: d1)
        try db.setGoal(2100, today: d1)
        try db.setGoal(1900, today: d2)
        XCTAssertEqual(try goalChanges(), [
            GoalHistory.Change(effectiveDate: d1, goalKcal: 2100),
            GoalHistory.Change(effectiveDate: d2, goalKcal: 1900),
        ])
        XCTAssertEqual(try db.settings().goalKcal, 1900)
        XCTAssertThrowsError(try db.setGoal(0, today: d2))
        XCTAssertThrowsError(try db.setGoal(-5, today: d2))
        XCTAssertEqual(try goalChanges().count, 2, "a rejected goal writes nothing")
    }

    /// Settings saves on every focus loss: an unchanged goal adds no row.
    func testSetGoalWithTheGoalInEffectWritesNothing() throws {
        try db.setGoal(2000, today: day)
        try db.setGoal(2000, today: day)
        try db.setGoal(2000, today: day.adding(days: 4))
        XCTAssertEqual(try goalChanges(), [GoalHistory.Change(effectiveDate: day, goalKcal: 2000)])

        try db.setGoal(nil, today: day.adding(days: 5))
        try db.setGoal(nil, today: day.adding(days: 6))
        XCTAssertEqual(try goalChanges().count, 2, "clearing an already cleared goal adds no row")
    }

    /// A change dated after today exists only if the clock moved back:
    /// "from today onward" wins over it.
    func testSetGoalDeletesChangesDatedAfterToday() throws {
        try db.setGoal(2000, today: day.adding(days: 5))
        try db.setGoal(1800, today: day)
        XCTAssertEqual(try goalChanges(), [GoalHistory.Change(effectiveDate: day, goalKcal: 1800)])
    }

    /// The goal in effect writes nothing, but a change dated after today is
    /// still deleted.
    func testSetGoalDeletesLaterChangesEvenWhenItWritesNothing() throws {
        try db.setGoal(2000, today: day)
        try db.setGoal(1800, today: day.adding(days: 5))
        try db.setGoal(2000, today: day.adding(days: 2))
        XCTAssertEqual(try goalChanges(), [GoalHistory.Change(effectiveDate: day, goalKcal: 2000)])
    }

    func testGoalHistorySkipsAMalformedDate() throws {
        try db.writer.write {
            try $0.execute(sql: "INSERT INTO goal_change (effective_date, goal_kcal) VALUES ('2026-13-40', 1500), ('2026-12-07', 1800)")
        }
        XCTAssertEqual(try goalChanges(), [GoalHistory.Change(effectiveDate: day, goalKcal: 1800)])
    }

    func testClearingTheGoal() throws {
        try db.setGoal(nil, today: day)
        XCTAssertEqual(try goalChanges(), [], "clearing with no goal on record writes nothing")

        try db.setGoal(2000, today: day)
        try db.setGoal(nil, today: day.adding(days: 2))
        XCTAssertEqual(try goalChanges(), [
            GoalHistory.Change(effectiveDate: day, goalKcal: 2000),
            GoalHistory.Change(effectiveDate: day.adding(days: 2), goalKcal: nil),
        ])
        XCTAssertNil(try db.settings().goalKcal)
    }

    /// v11 moves the `goal_kcal` setting to one `goal_change` row dated
    /// yesterday, and deletes the setting in every case.
    func testV11MovesTheGoalToHistoryDatedYesterday() throws {
        for (value, expected) in [("1700", 1700), (nil, nil), ("abc", nil), ("0", nil), ("-5", nil), ("inf", nil)]
            as [(String?, Double?)] {
            let queue = try DatabaseQueue()
            try Migrations.migrator.migrate(queue, upTo: "v10")
            if let value {
                try queue.write {
                    try $0.execute(sql: "INSERT INTO setting (key, value) VALUES ('goal_kcal', ?)", arguments: [value])
                }
            }
            // v11 reads the clock: a run across midnight may date the row
            // the day before either of these.
            let before = LocalDate.today()
            try Migrations.migrator.migrate(queue)
            let after = LocalDate.today()
            let changes = try queue.read { try GoalHistory.fetch($0).changes }
            if let expected {
                XCTAssertEqual(changes.map(\.goalKcal), [expected], value ?? "no goal")
                XCTAssertTrue(
                    [before.adding(days: -1), after.adding(days: -1)].contains(changes.first?.effectiveDate),
                    "dated yesterday")
            } else {
                XCTAssertEqual(changes, [], value ?? "no goal")
            }
            XCTAssertEqual(
                try queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM setting WHERE key = 'goal_kcal'") }, 0,
                value ?? "no goal")
        }
    }

    func testGoalChangeRejectsAMissingDateAndANonPositiveGoal() throws {
        XCTAssertThrowsError(try db.writer.write {
            try $0.execute(sql: "INSERT INTO goal_change (effective_date, goal_kcal) VALUES (NULL, 1800)")
        }) { XCTAssertEqual(($0 as? DatabaseError)?.resultCode, .SQLITE_CONSTRAINT) }
        XCTAssertThrowsError(try db.writer.write {
            try $0.execute(sql: "INSERT INTO goal_change (effective_date, goal_kcal) VALUES ('2026-12-07', 0)")
        }) { XCTAssertEqual(($0 as? DatabaseError)?.resultCode, .SQLITE_CONSTRAINT) }
    }

    /// The upgrade changes nothing on screen, and a goal changed on the day
    /// of the upgrade leaves earlier days alone.
    func testAfterV11ANewGoalLeavesLastWeekAlone() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GoalV11-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: folder.appending(path: "personal.sqlite").path(percentEncoded: false))
        try Migrations.migrator.migrate(queue, upTo: "v10")
        try queue.write { try $0.execute(sql: "INSERT INTO setting (key, value) VALUES ('goal_kcal', '1700')") }
        try queue.close()

        let upgraded = try AppDatabase.openPersonal(directory: folder)
        // After the migration, so a run across midnight can only put today
        // after the migrated row, which every assertion below allows.
        let today = LocalDate.today()
        let lastWeek = today.adding(days: -7)
        func goal(on date: LocalDate) throws -> Double? {
            try upgraded.reader.read { try GoalHistory.fetch($0).goal(on: date) }
        }
        XCTAssertEqual(try goal(on: lastWeek), 1700)
        XCTAssertEqual(try goal(on: today), 1700)

        try upgraded.setGoal(1900, today: today)
        XCTAssertEqual(try goal(on: lastWeek), 1700)
        XCTAssertEqual(try goal(on: today.adding(days: -1)), 1700)
        XCTAssertEqual(try goal(on: today), 1900)
    }

    func testExerciseLimitsRoundTripClearAndRejectBadValues() throws {
        XCTAssertNil(try db.settings().exercisePercent)
        XCTAssertNil(try db.settings().exerciseMaxKcal)

        try db.setExercisePercent(50)
        try db.setExerciseMaxKcal(300)
        XCTAssertEqual(try db.settings().exercisePercent, 50)
        XCTAssertEqual(try db.settings().exerciseMaxKcal, 300)

        for percent in [0, 100, -5, 33.5] {
            XCTAssertThrowsError(try db.setExercisePercent(percent)) {
                XCTAssertEqual($0 as? AppDatabaseError, .exercisePercentOutOfRange, "\(percent)")
            }
        }
        for kcal in [0.0, -1, .infinity] {
            XCTAssertThrowsError(try db.setExerciseMaxKcal(kcal)) {
                XCTAssertEqual($0 as? AppDatabaseError, .exerciseMaxNotPositive, "\(kcal)")
            }
        }
        // A rejected value leaves the saved one.
        XCTAssertEqual(try db.settings().exercisePercent, 50)
        XCTAssertEqual(try db.settings().exerciseMaxKcal, 300)

        try db.setExercisePercent(1)
        try db.setExercisePercent(99)
        XCTAssertEqual(try db.settings().exercisePercent, 99)

        try db.setExercisePercent(nil)
        try db.setExerciseMaxKcal(nil)
        XCTAssertNil(try db.settings().exercisePercent)
        XCTAssertNil(try db.settings().exerciseMaxKcal)
    }

    /// A stored value the setters wouldn't accept, as from an edited or
    /// imported database, reads as no limit.
    func testExerciseLimitsOutOfRangeInTheDatabaseReadAsNoLimit() throws {
        for (percent, max) in [("150", "-5"), ("-5", "0"), ("nan", "nan"), ("33.5", "inf"), ("ten", "ten")] {
            try db.writer.write {
                try AppSettings.write($0, key: .exercisePercent, value: percent)
                try AppSettings.write($0, key: .exerciseMaxKcal, value: max)
            }
            XCTAssertNil(try db.settings().exercisePercent, percent)
            XCTAssertNil(try db.settings().exerciseMaxKcal, max)
        }
    }

    func testStepSettings() throws {
        XCTAssertNil(try db.settings().stepsSince)
        XCTAssertEqual(try db.settings().stepBaseline, 5000)
        try db.setStepBaseline(0)
        XCTAssertEqual(try db.settings().stepBaseline, 0)
        try db.setStepBaseline(100_000)
        for steps in [-1, 100_001, 7000.5, .nan, .infinity] {
            XCTAssertThrowsError(try db.setStepBaseline(steps))
        }
        XCTAssertEqual(try db.settings().stepBaseline, 100_000)
        for text in ["-1", "nan", "1e9", "many"] {
            try db.writer.write { try AppSettings.write($0, key: .stepBaseline, value: text) }
            XCTAssertEqual(try db.settings().stepBaseline, 5000, text)
        }
        try db.setStepBaseline(nil)
        XCTAssertEqual(try db.settings().stepBaseline, 5000)

        XCTAssertNil(try db.settings().stepGoal)
        try db.setStepGoal(10_000)
        for steps in [0, -1, 100_001, 7000.5, .nan] {
            XCTAssertThrowsError(try db.setStepGoal(steps))
        }
        XCTAssertEqual(try db.settings().stepGoal, 10_000)
        try db.writer.write { try AppSettings.write($0, key: .stepGoal, value: "0") }
        XCTAssertNil(try db.settings().stepGoal)
        try db.setStepGoal(nil)
        XCTAssertNil(try db.settings().stepGoal)
    }

    /// `off` needs no migration: `setting` checks only the key.
    func testExerciseModeOffRoundTrips() throws {
        try db.setExerciseMode(.off)
        XCTAssertEqual(try db.settings().exerciseMode, .off)
        try db.setExerciseMode(.addsToBudget)
        XCTAssertEqual(try db.settings().exerciseMode, .addsToBudget)
    }

    // MARK: Apple Health (v12)

    /// Turns Apple Health on from before the fixtures' workouts and returns
    /// the state a sync starts from.
    private func healthState() throws -> HealthSyncState {
        try db.setHealthSync(since: HealthFixtures.start.addingTimeInterval(-86_400))
        return try XCTUnwrap(db.healthSyncState())
    }

    func testV12KeepsExercise() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v11")
        try queue.write {
            try $0.execute(sql: """
                INSERT INTO exercise_entry (date, description, kcal, created_at) VALUES ('2026-12-07', 'Run', 300, 5)
                """)
        }
        try Migrations.migrator.migrate(queue)
        let entries = try queue.read { try ExerciseEntry.fetchAll($0) }
        XCTAssertEqual(entries, [ExerciseEntry(id: 1, date: day, description: "Run", kcal: 300, createdAt: 5)])
        XCTAssertEqual(entries.first?.isSynced, false)
    }

    func testWorkoutsAreAddedOnceEvenWithANewID() throws {
        let state = try healthState()
        var workout = HealthFixtures.workout()
        for _ in 1...2 {
            XCTAssertTrue(try db.applyWorkouts([workout], deleted: [], newAnchor: nil, expected: state))
        }
        workout.id = UUID()
        try db.applyWorkouts([workout, workout], deleted: [], newAnchor: nil, expected: state)
        XCTAssertEqual(try db.healthEntries().map(\.healthUuid), [workout.id.uuidString])

        // Another app's workout at the same time is a different one.
        try db.applyWorkouts([HealthFixtures.garmin()], deleted: [], newAnchor: nil, expected: state)
        XCTAssertEqual(try db.healthEntries().count, 2)
        // Even with exactly the same start and end.
        try db.applyWorkouts(
            [HealthFixtures.workout(source: "Strava")], deleted: [], newAnchor: nil, expected: state)
        XCTAssertEqual(Set(try db.healthEntries().map(\.sourceName)), ["Fitness", "Garmin Connect", "Strava"])
    }

    func testAWorkoutDeletedInTrimStaysDeleted() throws {
        let state = try healthState()
        var workout = HealthFixtures.workout()
        try db.applyWorkouts([workout], deleted: [], newAnchor: nil, expected: state)
        try db.deleteExercise(id: XCTUnwrap(db.healthEntries().first?.id))
        try db.applyWorkouts([workout], deleted: [], newAnchor: nil, expected: state)
        workout.id = UUID()
        try db.applyWorkouts([workout], deleted: [], newAnchor: nil, expected: state)
        XCTAssertEqual(try db.healthEntries(), [])

        // The new ID is the one Health knows, so a restore uses it.
        let deleted = try db.reader.read { try DeletedWorkout.fetchAll($0) }
        XCTAssertEqual(deleted.map(\.healthUuid), [workout.id.uuidString])
    }

    func testRestoreWorkoutPutsItBackOnItsDayOnce() throws {
        let state = try healthState()
        var workout = HealthFixtures.workout()
        try db.applyWorkouts([workout], deleted: [], newAnchor: nil, expected: state)
        let row = try XCTUnwrap(db.healthEntries().first)
        try db.updateExercise(row, description: "Intervals", kcal: 500)
        try db.deleteExercise(id: row.id!)

        // Health's values now, and the day it was on, whatever zone is read.
        workout.kcal = 220
        workout.timeZone = TimeZone(identifier: "Pacific/Auckland")
        for _ in 1...2 { try db.restoreWorkout(workout) }
        let restored = try db.healthEntries()
        XCTAssertEqual(restored.map(\.kcal), [220])
        XCTAssertEqual(restored.map(\.description), ["HIIT"])
        XCTAssertEqual(restored.map(\.date), [LocalDate(year: 2026, month: 12, day: 8)])

        try db.applyWorkouts([workout], deleted: [], newAnchor: nil, expected: state)
        XCTAssertEqual(try db.healthEntries().count, 1, "the next sync adds nothing")
        try db.deleteExercise(id: XCTUnwrap(db.healthEntries().first?.id))
        XCTAssertEqual(try db.healthEntries(), [], "and it can be deleted again")
    }

    func testDeletingTypedInExerciseRemembersNothing() throws {
        try db.deleteExercise(id: db.addExercise(date: day, description: "Run", kcal: 300).id!)
        XCTAssertEqual(try db.reader.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM health_deleted") }, 0)
    }

    func testAWorkoutDeletedInHealthIsRemoved() throws {
        let state = try healthState()
        let workout = HealthFixtures.workout()
        let typed = try db.addExercise(date: day, description: "Run", kcal: 300)
        try db.applyWorkouts([workout, HealthFixtures.garmin()], deleted: [], newAnchor: nil, expected: state)
        try db.applyWorkouts([], deleted: [workout.id, UUID()], newAnchor: nil, expected: state)
        XCTAssertEqual(try db.healthEntries().map(\.sourceName), ["Garmin Connect"])
        XCTAssertNotNil(try db.reader.read { try ExerciseEntry.fetchOne($0, key: typed.id!) })
    }

    func testEditedCaloriesSurviveButADescriptionEditDoesNotBlockLateCalories() throws {
        let state = try healthState()
        let named = HealthFixtures.workout(kcal: nil)
        let edited = HealthFixtures.workout(offset: 60, kcal: nil)
        try db.applyWorkouts([named, edited], deleted: [], newAnchor: nil, expected: state)
        let rows = try db.healthEntries()
        try db.updateExercise(rows[0], description: "Intervals", kcal: 0)
        try db.updateExercise(rows[1], description: "HIIT", kcal: 150)
        XCTAssertEqual(try db.workoutsWithoutCalories(from: .distantPast), [named.id])

        try db.fillWorkoutCalories([named, edited].map {
            var late = $0
            late.kcal = 400
            return late
        })
        XCTAssertEqual(try db.healthEntries().map(\.kcal), [400, 150])
        XCTAssertEqual(try db.healthEntries().map(\.description), ["Intervals", "HIIT"])
        XCTAssertEqual(try db.healthEntries().map(\.kcalEdited), [false, true])
    }

    /// The sheet was opened before the calories arrived, and saved after.
    func testSavingWithoutCaloriesKeepsOnesThatJustArrived() throws {
        var workout = HealthFixtures.workout(kcal: nil)
        try db.applyWorkouts([workout], deleted: [], newAnchor: nil, expected: healthState())
        let opened = try XCTUnwrap(db.healthEntries().first)
        XCTAssertEqual(opened.kcal, 0)
        workout.kcal = 312
        try db.fillWorkoutCalories([workout])

        try db.updateExercise(opened, description: "Intervals", kcal: nil)
        let saved = try XCTUnwrap(db.healthEntries().first)
        XCTAssertEqual(saved.description, "Intervals")
        XCTAssertEqual(saved.kcal, 312)
        XCTAssertFalse(saved.kcalEdited)
    }

    func testSavingWithoutCaloriesStillLetsThemArriveLater() throws {
        var workout = HealthFixtures.workout(kcal: nil)
        try db.applyWorkouts([workout], deleted: [], newAnchor: nil, expected: healthState())
        try db.updateExercise(XCTUnwrap(db.healthEntries().first), description: "Intervals", kcal: nil)
        workout.kcal = 312
        try db.fillWorkoutCalories([workout])
        XCTAssertEqual(try db.healthEntries().map(\.kcal), [312])
    }

    /// While the sheet was open, a sync replaced the workout with another,
    /// which got the same row ID.
    func testSavingAnEditNeverChangesAnotherWorkout() throws {
        let state = try healthState()
        let (first, second) = (HealthFixtures.workout(), HealthFixtures.garmin())
        try db.applyWorkouts([first], deleted: [], newAnchor: nil, expected: state)
        let opened = try XCTUnwrap(db.healthEntries().first)
        try db.applyWorkouts([second], deleted: [first.id], newAnchor: nil, expected: state)
        let replaced = try db.healthEntries()
        XCTAssertEqual(replaced.map(\.id), [opened.id])
        XCTAssertEqual(replaced.map(\.sourceName), ["Garmin Connect"])

        XCTAssertThrowsError(try db.updateExercise(opened, description: "Intervals", kcal: 210)) {
            XCTAssertEqual($0 as? AppDatabaseError, .notFound)
        }
        XCTAssertEqual(try db.healthEntries(), replaced)
    }

    /// A sync's result is dropped when what it started from has changed.
    func testAStaleSyncResultIsDropped() throws {
        let changes: [(String, (AppDatabase) throws -> Void)] = [
            ("turned off", { try $0.setHealthSync(since: nil) }),
            ("turned on again", { try $0.setHealthSync(since: HealthFixtures.start) }),
            ("exercise off", { try $0.setExerciseMode(.off) }),
            ("another sync finished", { db in
                let state = try XCTUnwrap(db.healthSyncState())
                try db.applyWorkouts([], deleted: [], newAnchor: "phone:other", expected: state)
            }),
        ]
        for (name, change) in changes {
            db = try AppDatabase.inMemory()
            let state = try healthState()
            try change(db)
            XCTAssertFalse(
                try db.applyWorkouts([HealthFixtures.workout()], deleted: [], newAnchor: "phone:a", expected: state), name)
            XCTAssertEqual(try db.healthEntries(), [], name)
            XCTAssertNotEqual(try db.healthAnchor(), "phone:a", name)
        }
    }

    /// 18:00 UTC is the next day in Auckland, and the same day in Toronto.
    func testAWorkoutBelongsToTheDayItStartedWhereItWasRecorded() {
        func date(_ zone: String, offset: Double = 0) -> LocalDate {
            HealthFixtures.workout(offset: offset, minutes: 120, timeZone: TimeZone(identifier: zone)).entry.date
        }
        let december8 = LocalDate(year: 2026, month: 12, day: 8)
        XCTAssertEqual(date("Pacific/Auckland"), december8.adding(days: 1))
        XCTAssertEqual(date("America/Toronto"), december8)
        XCTAssertEqual(date("UTC", offset: 359), december8, "23:59, ending the next day")
        XCTAssertEqual(
            HealthFixtures.workout(timeZone: nil).entry.date, LocalDate(containing: HealthFixtures.start), "the phone's zone")
    }

    func testWorkoutCaloriesAreWholeAndNeverNegative() {
        for (kcal, expected) in [(210.5, 211), (0.45, 0), (-5, 0), (.infinity, 0), (nil, 0)] as [(Double?, Double)] {
            XCTAssertEqual(HealthFixtures.workout(kcal: kcal).entry.kcal, expected, "\(String(describing: kcal))")
        }
    }

    func testCountWorkoutSwitchesBackAndForth() throws {
        let state = try healthState()
        try db.applyWorkouts(
            [HealthFixtures.workout(), HealthFixtures.garmin()], deleted: [], newAnchor: nil, expected: state)
        func uncounted() throws -> [String] { Array(WorkoutOverlap.uncounted(try db.healthEntries()).values) }
        let rows = try db.healthEntries()
        XCTAssertEqual(rows.map(\.sourceName), ["Garmin Connect", "Fitness"])
        XCTAssertEqual(try uncounted(), ["Fitness"])
        try db.countWorkout(id: rows[0].id!)
        XCTAssertEqual(try uncounted(), ["Garmin Connect"])
        try db.countWorkout(id: rows[1].id!)
        XCTAssertEqual(try uncounted(), ["Fitness"])
        XCTAssertEqual(try db.healthEntries().map(\.preferred), [false, true])
    }

    func testCountWorkoutLeavesAnotherPairOnTheDayAlone() throws {
        let state = try healthState()
        func pair(_ offset: Double) -> [HealthWorkout] {
            [HealthFixtures.workout(offset: offset),
             HealthFixtures.workout(source: "Garmin Connect", offset: offset, kcal: 260)]
        }
        let (first, second) = (pair(0), pair(120))
        try db.applyWorkouts(first + second, deleted: [], newAnchor: nil, expected: state)
        func count(_ workout: HealthWorkout) throws {
            let row = try db.healthEntries().first { $0.healthUuid == workout.id.uuidString }
            try db.countWorkout(id: XCTUnwrap(row?.id))
        }
        func uncounted() throws -> Set<String> { Set(WorkoutOverlap.uncounted(try db.healthEntries()).keys) }

        try count(first[1])
        try count(second[1])
        XCTAssertEqual(try uncounted(), [first[0].id.uuidString, second[0].id.uuidString])
        try count(second[0])
        XCTAssertEqual(try uncounted(), [first[0].id.uuidString, second[1].id.uuidString])
    }

    func testAnUnreadableHealthDateReadsAsOff() throws {
        try db.writer.write { try AppSettings.write($0, key: .healthSince, value: "soon") }
        XCTAssertNil(try db.settings().healthSince)
        XCTAssertNil(try db.healthSyncState())
    }

    func testExerciseEntries() throws {
        let run = try db.addExercise(date: day, description: "Run", kcal: 300)
        try db.updateExercise(run, description: "Long run", kcal: 450)
        let stored = try db.reader.read { try ExerciseEntry.fetchOne($0, key: run.id!) }
        XCTAssertEqual(stored?.description, "Long run")
        XCTAssertEqual(stored?.kcal, 450)
        try db.deleteExercise(id: run.id!)
        XCTAssertEqual(try db.reader.read { try ExerciseEntry.fetchCount($0) }, 0)
    }

    func testCheckConstraintsRejectBadRows() throws {
        XCTAssertThrowsError(try db.writer.write { db in
            try db.execute(sql: """
                INSERT INTO log_entry (date, slot, created_at, kind, name, source, basis, kcal, quantity, unit)
                VALUES ('2026-12-07', 'brunch', 0, 'food', 'x', 'manual', 'g', 1, 1, 'base')
                """)
        })
        // A quick add must have no source.
        XCTAssertThrowsError(try db.writer.write { db in
            try db.execute(sql: """
                INSERT INTO log_entry (date, slot, created_at, kind, name, source, basis, kcal, quantity, unit)
                VALUES ('2026-12-07', 'lunch', 0, 'quick', 'x', 'manual', 'serving', 1, 1, 'serving')
                """)
        })
        // The serving unit only goes with the serving basis.
        XCTAssertThrowsError(try db.writer.write { db in
            try db.execute(sql: """
                INSERT INTO log_entry (date, slot, created_at, kind, name, source, basis, kcal, quantity, unit)
                VALUES ('2026-12-07', 'lunch', 0, 'food', 'x', 'manual', 'g', 1, 1, 'serving')
                """)
        })

        // Meal items.
        let food = try db.saveFood(appleDraft(), id: nil)
        let meal = try db.createMeal(name: "Meal")
        let insertItem = { (unit: String, label: String?, amount: Double?, basis: String) in
            try self.db.writer.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO meal_item (meal_id, food_id, quantity, unit, portion_label, portion_amount, basis, sort_order)
                        VALUES (?, ?, 1, ?, ?, ?, ?, 0)
                        """,
                    arguments: [meal.id, food.id, unit, label, amount, basis])
            }
        }
        XCTAssertNoThrow(try insertItem("portion", "1 medium", 182, "g"), "a valid row")
        XCTAssertThrowsError(try insertItem("portion", "1 medium", nil, "g"), "a label without an amount")
        XCTAssertThrowsError(try insertItem("portion", nil, nil, "g"), "a portion with no label")
        XCTAssertThrowsError(try insertItem("serving", nil, nil, "g"), "serving on a g basis")
    }

    // MARK: Meals

    private let medium = AmountUnit.portion(label: "1 medium", amount: 182)

    private func mealItems(_ mealID: Int64) throws -> [MealItem] {
        try db.reader.read { try AppDatabase.mealItems($0, mealID: mealID) }
    }

    private func entryCount() throws -> Int {
        try db.reader.read { try LogEntry.fetchCount($0) }
    }

    /// Saves the food again with one value changed, keeping everything else.
    private func resave(_ food: Food, _ change: (inout FoodDraft) -> Void) throws {
        var draft = FoodDraft(food: food, portions: try db.portions(foodID: food.id!))
        change(&draft)
        try db.saveFood(draft, id: food.id)
    }

    func testLogMealCopiesCurrentValuesInOrderWithOneCreatedAt() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let bar = try db.saveFood(barDraft(), id: nil)
        let meal = try db.createMeal(name: "  Breakfast usual  ")
        XCTAssertEqual(meal.name, "Breakfast usual")
        try db.addMealItem(mealID: meal.id!, foodID: bar.id!, quantity: 2, unit: .serving)
        try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 1, unit: medium)
        // A later edit to the food is used when logging.
        try resave(apple) { $0.per100OrServing.kcal = 60 }

        XCTAssertEqual(try db.logMeal(id: meal.id!, date: day, slot: .lunch), 2)

        let entries = try db.reader.read {
            try LogEntry.order(Column("created_at"), Column("id")).fetchAll($0)
        }
        XCTAssertEqual(entries.map(\.name), ["Granola bar", "Apple"])
        XCTAssertEqual(Set(entries.map(\.createdAt)).count, 1)
        XCTAssertEqual(entries.map(\.slot), [.lunch, .lunch])
        XCTAssertEqual(entries.map(\.date), [day, day])
        XCTAssertEqual(entries[0].totals.kcal, 380, accuracy: 1e-9)
        XCTAssertEqual(entries[1].kcal, 60)
        XCTAssertEqual(entries[1].amountUnit, medium)
        XCTAssertEqual(entries[1].foodId, apple.id)
    }

    func testLogMealOnEmptyMealThrows() throws {
        let meal = try db.createMeal(name: "Empty")
        XCTAssertThrowsError(try db.logMeal(id: meal.id!, date: day, slot: .lunch)) {
            XCTAssertEqual($0 as? AppDatabaseError, .mealEmpty)
        }
        XCTAssertThrowsError(try db.createMeal(name: "   ")) {
            XCTAssertEqual($0 as? AppDatabaseError, .nameEmpty)
        }
    }

    func testLogMealWithUnavailableItemLogsNothing() throws {
        let cases: [(String, (inout FoodDraft) -> Void)] = [
            ("portion removed", { $0.portions = [PortionValue(label: "1 cup", amount: 125)] }),
            ("g to serving", { $0.basis = .serving; $0.servingLabel = "1 apple"; $0.portions = [] }),
            ("g to ml", { $0.basis = .ml }),
        ]
        for (label, change) in cases {
            db = try AppDatabase.inMemory()
            let bar = try db.saveFood(barDraft(), id: nil)
            let apple = try db.saveFood(appleDraft(), id: nil)
            let meal = try db.createMeal(name: "Snack")
            try db.addMealItem(mealID: meal.id!, foodID: bar.id!, quantity: 1, unit: .serving)
            // The g→ml case uses a base item, which a portion check alone would miss.
            let unit: AmountUnit = label == "g to ml" ? .base : medium
            try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 150, unit: unit)
            try resave(apple, change)

            XCTAssertThrowsError(try db.logMeal(id: meal.id!, date: day, slot: .snacks), label) {
                XCTAssertEqual($0 as? AppDatabaseError, .mealItemUnavailable(name: "Apple"), label)
            }
            XCTAssertEqual(try entryCount(), 0, label)
        }
    }

    func testPortionItemUsesThePortionsCurrentAmount() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let meal = try db.createMeal(name: "Apple")
        try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 2, unit: medium)
        try resave(apple) { $0.portions[0].amount = 200 }

        try db.logMeal(id: meal.id!, date: day, slot: .snacks)
        let logged = try XCTUnwrap(db.reader.read { try LogEntry.fetchOne($0) })
        XCTAssertEqual(logged.amountUnit, .portion(label: "1 medium", amount: 200))
        XCTAssertEqual(logged.quantity, 2)
    }

    func testSaveSlotAsMealSkipsWhatCantBeSaved() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let bar = try db.saveFood(barDraft(), id: nil)
        var draft = appleDraft()
        draft.name = "Pear"
        draft.cnfID = 1002
        let pear = try db.saveFood(draft, id: nil)
        var other = barDraft()
        other.barcode = nil
        other.name = "Cookie"
        let cookie = try db.saveFood(other, id: nil)

        try db.logFood(foodID: apple.id!, date: day, slot: .breakfast, quantity: 1, unit: medium)
        try db.quickAdd(kcal: 100, date: day, slot: .breakfast)
        try db.logFood(foodID: bar.id!, date: day, slot: .breakfast, quantity: 2, unit: .serving)
        try db.logFood(foodID: cookie.id!, date: day, slot: .breakfast, quantity: 1, unit: .serving)
        try db.logFood(foodID: pear.id!, date: day, slot: .breakfast, quantity: 1, unit: medium)
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .breakfast)
        // Drinks outside this slot on this day are not counted.
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .dinner)
        try db.addDrink(
            date: day.adding(days: 1), type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .breakfast)
        try db.deleteFood(id: cookie.id!)
        try resave(pear) { $0.portions = [] }

        let (meal, skipped) = try db.saveSlotAsMeal(name: "Breakfast", date: day, slot: .breakfast)
        XCTAssertEqual(skipped, 4, "quick add, deleted cookie, pear's lost portion, and the drink")
        let items = try mealItems(meal.id!)
        XCTAssertEqual(items.map(\.foodId), [apple.id!, bar.id!])
        XCTAssertEqual(items.map(\.amountUnit), [medium, .serving])
        XCTAssertEqual(items.map(\.quantity), [1, 2])
        XCTAssertEqual(items.map(\.basis), [.g, .serving])
        XCTAssertEqual(items.map(\.sortOrder), [0, 1])

        try db.quickAdd(kcal: 100, date: day, slot: .dinner)
        XCTAssertThrowsError(try db.saveSlotAsMeal(name: "Dinner", date: day, slot: .dinner)) {
            XCTAssertEqual($0 as? AppDatabaseError, .nothingToSave)
        }
        try db.addDrink(date: day, type: .wine, subtype: "red", abv: 12, volume: 142, count: 1, slot: .lunch)
        XCTAssertThrowsError(try db.saveSlotAsMeal(name: "Lunch", date: day, slot: .lunch)) {
            XCTAssertEqual($0 as? AppDatabaseError, .nothingToSave)
        }
        XCTAssertEqual(try db.reader.read { try Meal.fetchCount($0) }, 1)
    }

    func testDeletingFoodOrMealRemovesItemsAndKeepsEntries() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let bar = try db.saveFood(barDraft(), id: nil)
        let meal = try db.createMeal(name: "Snack")
        try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 1, unit: medium)
        try db.addMealItem(mealID: meal.id!, foodID: bar.id!, quantity: 1, unit: .serving)
        try db.logMeal(id: meal.id!, date: day, slot: .snacks)

        try db.deleteFood(id: apple.id!)
        XCTAssertEqual(try mealItems(meal.id!).map(\.foodId), [bar.id!])

        try db.deleteMeal(id: meal.id!)
        XCTAssertEqual(try db.reader.read { try MealItem.fetchCount($0) }, 0)
        XCTAssertEqual(try entryCount(), 2)
    }

    func testAddAndUpdateMealItemValidateAmount() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let meal = try db.createMeal(name: "Apple")
        XCTAssertThrowsError(try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 0, unit: .base)) {
            XCTAssertEqual($0 as? AppDatabaseError, .quantityNotPositive)
        }
        XCTAssertThrowsError(try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 1, unit: .serving)) {
            XCTAssertEqual($0 as? AppDatabaseError, .unitNotAllowed)
        }
        let item = try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 100, unit: .base)
        XCTAssertThrowsError(try db.updateMealItem(id: item.id!, quantity: -1, unit: .base)) {
            XCTAssertEqual($0 as? AppDatabaseError, .quantityNotPositive)
        }
        XCTAssertThrowsError(try db.updateMealItem(id: item.id!, quantity: 1, unit: .portion(label: "1 medium", amount: 1))) {
            XCTAssertEqual($0 as? AppDatabaseError, .unitNotAllowed)
        }

        // After a basis change, an update stores the food's new basis.
        try resave(apple) { $0.basis = .ml }
        try db.updateMealItem(id: item.id!, quantity: 250, unit: .base)
        XCTAssertEqual(try mealItems(meal.id!).first?.basis, .ml)
        XCTAssertEqual(try mealItems(meal.id!).first?.quantity, 250)
    }

    func testReorderAndDeleteMealItems() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let bar = try db.saveFood(barDraft(), id: nil)
        let meal = try db.createMeal(name: "Snack")
        let first = try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 1, unit: medium)
        let second = try db.addMealItem(mealID: meal.id!, foodID: bar.id!, quantity: 1, unit: .serving)
        let third = try db.addMealItem(mealID: meal.id!, foodID: apple.id!, quantity: 50, unit: .base)

        try db.reorderMealItems(mealID: meal.id!, ids: [third.id!, first.id!, second.id!])
        XCTAssertEqual(try mealItems(meal.id!).map(\.id), [third.id, first.id, second.id])
        XCTAssertThrowsError(try db.reorderMealItems(mealID: meal.id!, ids: [first.id!]))

        try db.deleteMealItem(id: first.id!)
        XCTAssertEqual(try mealItems(meal.id!).map(\.id), [third.id, second.id])

        try db.renameMeal(id: meal.id!, name: "Afternoon")
        XCTAssertEqual(try db.reader.read { try Meal.fetchOne($0, key: meal.id!) }?.name, "Afternoon")
    }

    func testMealCountCountsMealsNotItems() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let one = try db.createMeal(name: "One")
        let two = try db.createMeal(name: "Two")
        try db.addMealItem(mealID: one.id!, foodID: apple.id!, quantity: 1, unit: medium)
        try db.addMealItem(mealID: one.id!, foodID: apple.id!, quantity: 50, unit: .base)
        try db.addMealItem(mealID: two.id!, foodID: apple.id!, quantity: 1, unit: medium)
        XCTAssertEqual(try db.mealCount(usingFoodID: apple.id!), 2)
    }

    // MARK: Recipes

    private func grams(_ name: String, _ per100: Nutrients, portions: [PortionValue] = []) throws -> Food {
        try db.saveFood(FoodDraft(
            name: name, brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .g,
            servingLabel: nil, per100OrServing: per100, portions: portions), id: nil)
    }

    private func meal(_ id: Int64) throws -> Meal {
        try XCTUnwrap(db.reader.read { try Meal.fetchOne($0, key: id) })
    }

    /// The linked food as it is now.
    private func recipeFood(_ recipe: Meal) throws -> Food {
        try XCTUnwrap(db.reader.read { try Food.fetchOne($0, key: recipe.recipeFoodId!) })
    }

    private func assertNutrients(
        _ actual: Nutrients, _ kcal: Double, _ protein: Double?, _ fat: Double?, _ carbs: Double?,
        _ message: String = "", file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(actual.kcal, kcal, accuracy: 1e-9, message, file: file, line: line)
        for (value, expected) in [(actual.protein, protein), (actual.fat, fat), (actual.carbs, carbs)] {
            if let value, let expected {
                XCTAssertEqual(value, expected, accuracy: 1e-9, message, file: file, line: line)
            } else {
                XCTAssertEqual(value, expected, message, file: file, line: line)
            }
        }
    }

    /// Chili: 800 g beans and 2 × 1 can of tomato (400 g), in 4 servings.
    /// In all: 1120 kcal, P 64, F 8, C 192.
    private func chili() throws -> (recipe: Meal, beans: Food, tomato: Food, items: [MealItem]) {
        let beans = try grams("Beans", Nutrients(kcal: 120, protein: 7, fat: 0.5, carbs: 20))
        let tomato = try grams(
            "Tomato", Nutrients(kcal: 20, protein: 1, fat: 0.5, carbs: 4),
            portions: [PortionValue(label: "1 can", amount: 400)])
        let recipe = try db.createRecipe(name: " Chili ")
        let first = try db.addMealItem(mealID: recipe.id!, foodID: beans.id!, quantity: 800, unit: .base)
        let second = try db.addMealItem(
            mealID: recipe.id!, foodID: tomato.id!, quantity: 2, unit: .portion(label: "1 can", amount: 400))
        try db.setServings(mealID: recipe.id!, servings: 4)
        return (try meal(recipe.id!), beans, tomato, [first, second])
    }

    func testLoggingARecipeAddsOneEntryForTheServings() throws {
        let (recipe, _, _, _) = try chili()
        XCTAssertEqual(recipe.name, "Chili")
        XCTAssertEqual(recipe.servings, 4)

        let logged = try db.logFood(
            foodID: recipe.recipeFoodId!, date: day, slot: .dinner, quantity: 1.5, unit: .serving)

        XCTAssertEqual(try entryCount(), 1)
        let stored = try entry(logged.id!)
        XCTAssertEqual(stored.name, "Chili")
        XCTAssertEqual(stored.foodId, recipe.recipeFoodId)
        assertNutrients(stored.totals, 420, 24, 3, 72)
    }

    func testRecipeFollowsItsIngredientsAndServings() throws {
        let (recipe, beans, tomato, items) = try chili()
        let id = recipe.id!
        let logged = try db.logFood(
            foodID: recipe.recipeFoodId!, date: day, slot: .dinner, quantity: 1, unit: .serving)
        assertNutrients(try recipeFood(recipe).nutrients, 280, 16, 2, 48)

        try db.setServings(mealID: id, servings: 2.5)
        assertNutrients(try recipeFood(recipe).nutrients, 448, 25.6, 3.2, 76.8, "servings")
        try db.setServings(mealID: id, servings: 4)

        try db.updateMealItem(id: items[0].id!, quantity: 400, unit: .base)
        assertNutrients(try recipeFood(recipe).nutrients, 160, 9, 1.5, 28, "amount")

        try resave(beans) { $0.per100OrServing.kcal = 220 }
        assertNutrients(try recipeFood(recipe).nutrients, 260, 9, 1.5, 28, "food's values")

        try resave(tomato) { $0.portions[0].amount = 200 }
        assertNutrients(try recipeFood(recipe).nutrients, 240, 8, 1, 24, "portion's amount")

        let oil = try grams("Oil", Nutrients(kcal: 900, protein: nil, fat: 100, carbs: 0))
        let oilItem = try db.addMealItem(mealID: id, foodID: oil.id!, quantity: 20, unit: .base)
        // Unknown counts as 0 (TODO item 5): the oil's unknown protein adds 0.
        assertNutrients(try recipeFood(recipe).nutrients, 285, 8, 6, 24, "added, with unknown protein")

        try db.deleteMealItem(id: oilItem.id!)
        assertNutrients(try recipeFood(recipe).nutrients, 240, 8, 1, 24, "deleted")

        XCTAssertEqual(try entry(logged.id!), logged, "a logged entry never changes")
    }

    func testRecipeKeepsItsLastValuesWhileAnIngredientIsUnavailable() throws {
        let cases: [(String, (inout FoodDraft) -> Void, AmountUnit, Double)] = [
            // Tomato fixed as 800 g: the same 1120 kcal in all.
            ("portion removed", { $0.portions = [] }, .base, 560),
            ("g to ml", { $0.basis = .ml }, .base, 560),
            // 800 servings of 20 kcal, with 960 kcal of beans.
            ("g to serving", { $0.basis = .serving; $0.servingLabel = "1 can"; $0.portions = [] }, .serving, 8480),
        ]
        for (label, change, unit, fixedKcal) in cases {
            db = try AppDatabase.inMemory()
            let (recipe, _, tomato, items) = try chili()
            try resave(tomato, change)
            assertNutrients(try recipeFood(recipe).nutrients, 280, 16, 2, 48, label)

            // It can still be logged, and a change of servings waits.
            try db.logFood(foodID: recipe.recipeFoodId!, date: day, slot: .lunch, quantity: 1, unit: .serving)
            try db.setServings(mealID: recipe.id!, servings: 2)
            assertNutrients(try recipeFood(recipe).nutrients, 280, 16, 2, 48, label)

            try db.updateMealItem(id: items[1].id!, quantity: 800, unit: unit)
            XCTAssertEqual(try recipeFood(recipe).kcal, fixedKcal, accuracy: 1e-9, label)
        }
    }

    func testServingsMustBeAboveZeroAndFinite() throws {
        let (recipe, _, _, _) = try chili()
        for servings in [0, -1, .infinity, .nan] as [Double] {
            XCTAssertThrowsError(try db.setServings(mealID: recipe.id!, servings: servings)) {
                XCTAssertEqual($0 as? AppDatabaseError, .servingsNotPositive)
            }
        }
        XCTAssertEqual(try meal(recipe.id!).servings, 4)
        XCTAssertEqual(try recipeFood(recipe).kcal, 280, accuracy: 1e-9)

        let plain = try db.createMeal(name: "Meal")
        XCTAssertThrowsError(try db.setServings(mealID: plain.id!, servings: 2))
        XCTAssertFalse(try meal(plain.id!).isRecipe)
    }

    func testRecipeCanBeInAMealButNotInARecipe() throws {
        let (recipe, _, _, items) = try chili()
        let other = try db.createRecipe(name: "Chili dog")
        for target in [other, recipe] {
            XCTAssertThrowsError(try db.addMealItem(
                mealID: target.id!, foodID: recipe.recipeFoodId!, quantity: 1, unit: .serving)
            ) {
                XCTAssertEqual($0 as? AppDatabaseError, .recipeInRecipe(name: "Chili"))
            }
        }
        XCTAssertEqual(try mealItems(other.id!), [])

        let lunch = try db.createMeal(name: "Lunch")
        try db.addMealItem(mealID: lunch.id!, foodID: recipe.recipeFoodId!, quantity: 2, unit: .serving)
        XCTAssertEqual(try db.logMeal(id: lunch.id!, date: day, slot: .lunch), 1)

        let logged = try XCTUnwrap(db.reader.read { try LogEntry.fetchOne($0) })
        XCTAssertEqual(logged.totals.kcal, 560, accuracy: 1e-9)

        // With no ingredients left, its values are those of the last one
        // removed, so a meal with it logs nothing and "Save as meal" skips it.
        try db.deleteMealItem(id: items[1].id!)
        try db.deleteMealItem(id: items[0].id!)
        XCTAssertThrowsError(try db.logMeal(id: lunch.id!, date: day, slot: .dinner)) {
            XCTAssertEqual($0 as? AppDatabaseError, .recipeEmpty(name: "Chili"))
        }
        XCTAssertEqual(try entryCount(), 1)
        XCTAssertThrowsError(try db.saveSlotAsMeal(name: "Copy", date: day, slot: .lunch)) {
            XCTAssertEqual($0 as? AppDatabaseError, .nothingToSave)
        }

        let bar = try db.saveFood(barDraft(), id: nil)
        try db.addMealItem(mealID: recipe.id!, foodID: bar.id!, quantity: 4, unit: .serving)
        XCTAssertEqual(try db.logMeal(id: lunch.id!, date: day, slot: .dinner), 1)
        XCTAssertEqual(try db.saveSlotAsMeal(name: "Copy", date: day, slot: .lunch).skipped, 0)
    }

    func testAnIngredientsFoodCantBeDeleted() throws {
        let (recipe, beans, _, items) = try chili()
        let soup = try db.createRecipe(name: "bean soup")
        let soupItem = try db.addMealItem(mealID: soup.id!, foodID: beans.id!, quantity: 100, unit: .base)
        let lunch = try db.createMeal(name: "Lunch")
        try db.addMealItem(mealID: lunch.id!, foodID: beans.id!, quantity: 100, unit: .base)

        XCTAssertEqual(try db.recipeNames(usingFoodID: beans.id!), ["bean soup", "Chili"])
        XCTAssertThrowsError(try db.deleteFood(id: beans.id!)) {
            XCTAssertEqual($0 as? AppDatabaseError, .usedInRecipes(names: ["bean soup", "Chili"]))
        }
        XCTAssertEqual(try mealItems(recipe.id!).count, 2)
        XCTAssertEqual(try mealItems(lunch.id!).count, 1)

        try db.deleteMealItem(id: items[0].id!)
        try db.deleteMealItem(id: soupItem.id!)
        XCTAssertEqual(try db.recipeNames(usingFoodID: beans.id!), [], "a meal doesn't count")
        try db.deleteFood(id: beans.id!)
        XCTAssertEqual(try mealItems(lunch.id!), [])
    }

    func testRenamingAndDeletingARecipeIncludesItsFood() throws {
        let (recipe, beans, tomato, _) = try chili()
        let lunch = try db.createMeal(name: "Lunch")
        try db.addMealItem(mealID: lunch.id!, foodID: recipe.recipeFoodId!, quantity: 1, unit: .serving)
        let logged = try db.logFood(
            foodID: recipe.recipeFoodId!, date: day, slot: .lunch, quantity: 1, unit: .serving)

        try db.renameMeal(id: recipe.id!, name: "Bean chili")
        XCTAssertEqual(try meal(recipe.id!).name, "Bean chili")
        XCTAssertEqual(try recipeFood(recipe).name, "Bean chili")
        XCTAssertEqual(try entry(logged.id!).name, "Chili")

        XCTAssertEqual(try db.mealCount(usingFoodID: recipe.recipeFoodId!), 1)
        try db.deleteMeal(id: recipe.id!)
        XCTAssertEqual(try db.reader.read { try Food.order(Column("id")).fetchAll($0).map(\.id) }, [beans.id, tomato.id])
        XCTAssertEqual(try db.reader.read { try Meal.fetchAll($0).map(\.name) }, ["Lunch"])
        XCTAssertEqual(try db.reader.read { try MealItem.fetchCount($0) }, 0)
        XCTAssertNil(try entry(logged.id!).foodId)
        XCTAssertEqual(try entry(logged.id!).totals.kcal, 280, accuracy: 1e-9)
    }

    func testCreateRecipeFromMealCopiesItsItems() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let bar = try db.saveFood(barDraft(), id: nil)
        let snack = try db.createMeal(name: "Snack")
        let first = try db.addMealItem(mealID: snack.id!, foodID: apple.id!, quantity: 1, unit: medium)
        let second = try db.addMealItem(mealID: snack.id!, foodID: bar.id!, quantity: 2, unit: .serving)
        try db.reorderMealItems(mealID: snack.id!, ids: [second.id!, first.id!])
        let (before, itemsBefore) = (try meal(snack.id!), try mealItems(snack.id!))

        let recipe = try db.createRecipe(name: "Crumble", fromMealID: snack.id!)

        XCTAssertEqual(recipe.servings, 1)
        let copied = try mealItems(recipe.id!)
        XCTAssertEqual(copied.map(\.foodId), [bar.id!, apple.id!])
        XCTAssertEqual(copied.map(\.amountUnit), [.serving, medium])
        XCTAssertEqual(copied.map(\.quantity), [2, 1])
        // The apple's carbs are unknown, so they add 0 (TODO item 5).
        assertNutrients(
            try recipeFood(recipe).nutrients, 380 + 52 * 1.82, 8 + 0.3 * 1.82, 14 + 0.2 * 1.82, 2 * 29)
        XCTAssertEqual(try meal(snack.id!), before)
        XCTAssertEqual(try mealItems(snack.id!), itemsBefore)
    }

    func testCreateRecipeFromRecipeCopiesIngredientsAndServings() throws {
        let (source, _, _, _) = try chili()
        let (before, itemsBefore, foodBefore) = (try meal(source.id!), try mealItems(source.id!), try recipeFood(source))

        let copy = try db.createRecipe(name: " Chili copy ", fromMealID: source.id!)

        XCTAssertNotEqual(copy.id, source.id)
        XCTAssertNotEqual(copy.recipeFoodId, source.recipeFoodId)
        XCTAssertEqual(copy.name, "Chili copy")
        XCTAssertEqual(try recipeFood(copy).name, "Chili copy")
        XCTAssertEqual(copy.servings, 4)
        let copied = try mealItems(copy.id!)
        XCTAssertEqual(copied.map(\.foodId), itemsBefore.map(\.foodId))
        XCTAssertEqual(copied.map(\.amountUnit), itemsBefore.map(\.amountUnit))
        XCTAssertEqual(copied.map(\.quantity), itemsBefore.map(\.quantity))
        XCTAssertEqual(copied.map(\.sortOrder), [0, 1])
        XCTAssertTrue(Set(copied.compactMap(\.id)).isDisjoint(with: itemsBefore.compactMap(\.id)))
        XCTAssertEqual(try recipeFood(copy).nutrients, foodBefore.nutrients)
        assertNutrients(try recipeFood(copy).nutrients, 280, 16, 2, 48)
        XCTAssertEqual(try meal(source.id!), before)
        XCTAssertEqual(try mealItems(source.id!), itemsBefore)
        XCTAssertEqual(try recipeFood(source), foodBefore)

        // The copy is its own recipe: changing it leaves the original alone.
        try db.updateMealItem(id: copied[0].id!, quantity: 400, unit: .base)
        try db.setServings(mealID: copy.id!, servings: 2)
        XCTAssertEqual(try meal(copy.id!).servings, 2)
        XCTAssertNotEqual(try recipeFood(copy).nutrients, foodBefore.nutrients)
        XCTAssertEqual(try meal(source.id!), before)
        XCTAssertEqual(try mealItems(source.id!), itemsBefore)
        XCTAssertEqual(try recipeFood(source), foodBefore)
    }

    func testCreateRecipeFromMealCreatesNothingWhenRefused() throws {
        let (recipe, _, tomato, _) = try chili()
        let apple = try db.saveFood(appleDraft(), id: nil)
        let bar = try db.saveFood(barDraft(), id: nil)
        let empty = try db.createMeal(name: "Empty")
        let withRecipe = try db.createMeal(name: "With recipe")
        try db.addMealItem(mealID: withRecipe.id!, foodID: bar.id!, quantity: 1, unit: .serving)
        try db.addMealItem(mealID: withRecipe.id!, foodID: recipe.recipeFoodId!, quantity: 1, unit: .serving)
        let unavailable = try db.createMeal(name: "Unavailable")
        try db.addMealItem(mealID: unavailable.id!, foodID: bar.id!, quantity: 1, unit: .serving)
        try db.addMealItem(mealID: unavailable.id!, foodID: apple.id!, quantity: 1, unit: medium)
        try resave(apple) { $0.portions = [] }
        // Recipes as the source (Duplicate recipe…).
        let emptyRecipe = try db.createRecipe(name: "Empty recipe")
        try resave(tomato) { $0.portions = [] }

        func counts() throws -> [Int] {
            try db.reader.read { [try Meal.fetchCount($0), try Food.fetchCount($0), try MealItem.fetchCount($0)] }
        }
        let before = try counts()
        let cases: [(Meal, AppDatabaseError)] = [
            (empty, .mealEmpty),
            (withRecipe, .recipeInRecipe(name: "Chili")),
            (unavailable, .mealItemUnavailable(name: "Apple")),
            (emptyRecipe, .mealEmpty),
            (recipe, .mealItemUnavailable(name: "Tomato")),
        ]
        for (source, expected) in cases {
            XCTAssertThrowsError(try db.createRecipe(name: "New", fromMealID: source.id!)) {
                XCTAssertEqual($0 as? AppDatabaseError, expected)
            }
            XCTAssertEqual(try counts(), before, source.name)
        }
        XCTAssertThrowsError(try db.createRecipe(name: "  ")) {
            XCTAssertEqual($0 as? AppDatabaseError, .nameEmpty)
        }
        XCTAssertEqual(try counts(), before)
    }

    // MARK: Meal slots

    private func slotList() throws -> [MealSlot] {
        try db.mealSlots().all
    }

    private func assertSlotError(
        _ expected: AppDatabaseError, file: StaticString = #filePath, line: UInt = #line, _ action: () throws -> Void
    ) {
        XCTAssertThrowsError(try action(), file: file, line: line) {
            XCTAssertEqual($0 as? AppDatabaseError, expected, file: file, line: line)
        }
    }

    func testFreshDatabaseHasTheFourDefaultSlots() throws {
        XCTAssertEqual(try db.mealSlots(), .defaults)
    }

    func testAddedSlotComesLastWithANewKeyAndTakesEntries() throws {
        let brunch = try db.addSlot(name: "  Brunch ")
        XCTAssertEqual(brunch.name, "Brunch")
        XCTAssertFalse([Slot.breakfast, .lunch, .dinner, .snacks].contains(brunch.slot))
        let second = try db.addSlot(name: "Supper")
        XCTAssertNotEqual(second.slot, brunch.slot)
        XCTAssertEqual(try slotList().map(\.name), ["Breakfast", "Lunch", "Dinner", "Snacks", "Brunch", "Supper"])

        let entry = try db.quickAdd(kcal: 300, date: day, slot: brunch.slot)
        XCTAssertEqual(try self.entry(entry.id!).slot, brunch.slot)
    }

    func testRenamingASlotRenamesItForPastEntries() throws {
        let entry = try db.quickAdd(kcal: 300, date: day, slot: .snacks)
        try db.renameSlot(.snacks, name: "Evening")
        XCTAssertEqual(try self.entry(entry.id!).slot, .snacks)
        XCTAssertEqual(try db.mealSlots().name(of: .snacks), "Evening")
        // Renaming to its own name in another case is allowed.
        try db.renameSlot(.snacks, name: "evening")
        XCTAssertEqual(try db.mealSlots().name(of: .snacks), "evening")
    }

    func testReorderPutsHiddenSlotsAfterTheVisibleOnes() throws {
        try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        XCTAssertEqual(try db.removeSlot(.lunch), .hidden)
        try db.reorderSlots([.snacks, .breakfast, .dinner])
        XCTAssertEqual(try slotList().map(\.slot), [.snacks, .breakfast, .dinner, .lunch])
        XCTAssertEqual(try slotList().map(\.sortOrder), [0, 1, 2, 3])
    }

    func testReorderRefusesAListThatIsntTheVisibleSlots() throws {
        try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        try db.removeSlot(.lunch)
        let before = try slotList()
        for order: [Slot] in [
            [.breakfast, .dinner],  // missing
            [.breakfast, .dinner, .snacks, Slot(rawValue: "extra")],  // extra
            [.breakfast, .dinner, .snacks, .lunch],  // hidden
            [.breakfast, .breakfast, .dinner],  // repeated
        ] {
            assertSlotError(.slotsChanged) { try db.reorderSlots(order) }
        }
        XCTAssertEqual(try slotList(), before)
    }

    func testRemovingDeletesAnUnusedSlotAndHidesAUsedOne() throws {
        XCTAssertEqual(try db.removeSlot(.dinner), .deleted)
        XCTAssertNil(try db.mealSlots().slot(.dinner))

        let entry = try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        XCTAssertEqual(try db.removeSlot(.lunch), .hidden)
        XCTAssertEqual(try db.mealSlots().hidden.map(\.slot), [.lunch])
        XCTAssertEqual(try self.entry(entry.id!).slot, .lunch)
    }

    func testRestoreMakesAHiddenSlotVisibleAfterTheVisibleOnes() throws {
        try db.quickAdd(kcal: 100, date: day, slot: .breakfast)
        try db.removeSlot(.breakfast)
        try db.restoreSlot(.breakfast)
        let slots = try db.mealSlots()
        XCTAssertTrue(slots.hidden.isEmpty)
        XCTAssertEqual(slots.visible.map(\.slot), [.lunch, .dinner, .snacks, .breakfast])
    }

    func testAddingAHiddenSlotsNameRestoresIt() throws {
        try db.quickAdd(kcal: 100, date: day, slot: .snacks)
        try db.removeSlot(.snacks)
        let restored = try db.addSlot(name: " SNACKS")
        XCTAssertEqual(restored.slot, .snacks)
        XCTAssertEqual(restored.name, "Snacks")
        XCTAssertEqual(try slotList().count, 4)
        XCTAssertEqual(try db.mealSlots().visible.last?.slot, .snacks)
    }

    func testSlotEditsRefuseBadNames() throws {
        assertSlotError(.nameEmpty) { try db.addSlot(name: "") }
        assertSlotError(.nameEmpty) { try db.addSlot(name: "   ") }
        assertSlotError(.nameEmpty) { try db.renameSlot(.lunch, name: " ") }
        assertSlotError(.slotNameTaken(name: "Lunch", hidden: false)) { try db.addSlot(name: " lunch ") }
        assertSlotError(.slotNameTaken(name: "Lunch", hidden: false)) { try db.renameSlot(.dinner, name: "LUNCH") }

        // Renaming onto a hidden slot's name is refused too.
        try db.quickAdd(kcal: 100, date: day, slot: .snacks)
        try db.removeSlot(.snacks)
        assertSlotError(.slotNameTaken(name: "Snacks", hidden: true)) { try db.renameSlot(.dinner, name: "snacks") }

        // Restoring is refused when a visible slot has taken the name. The
        // database is edited directly: the API keeps names unique.
        try db.writer.write { try $0.execute(sql: "UPDATE meal_slot SET name = 'Snacks' WHERE key = 'dinner'") }
        assertSlotError(.slotNameTaken(name: "Snacks", hidden: false)) { try db.restoreSlot(.snacks) }
        XCTAssertEqual(try db.mealSlots().slot(.snacks)?.hidden, true)
    }

    func testHiddenSlotsStayAfterTheVisibleOnes() throws {
        try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        try db.quickAdd(kcal: 100, date: day, slot: .breakfast)
        try db.removeSlot(.lunch)
        XCTAssertEqual(try slotList().map(\.slot), [.breakfast, .dinner, .snacks, .lunch])

        let brunch = try db.addSlot(name: "Brunch")
        XCTAssertEqual(brunch.sortOrder, 3)
        XCTAssertEqual(try slotList().map(\.slot), [.breakfast, .dinner, .snacks, brunch.slot, .lunch])

        try db.removeSlot(.breakfast)
        XCTAssertEqual(try slotList().map(\.slot), [.dinner, .snacks, brunch.slot, .lunch, .breakfast])

        try db.restoreSlot(.lunch)
        XCTAssertEqual(try slotList().map(\.slot), [.dinner, .snacks, brunch.slot, .lunch, .breakfast])
        XCTAssertEqual(try slotList().map(\.sortOrder), [0, 1, 2, 3, 4])
        XCTAssertEqual(try slotList().map(\.hidden), [false, false, false, false, true])
    }

    func testHiddenSlotIsDeletedWhenItsLastEntryGoes() throws {
        let first = try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        let second = try db.quickAdd(kcal: 200, date: day.adding(days: 1), slot: .lunch)
        try db.removeSlot(.lunch)

        // Deleting one entry keeps the slot, because another still uses it.
        try db.deleteEntry(id: first.id!)
        XCTAssertEqual(try db.mealSlots().slot(.lunch)?.hidden, true)
        try db.deleteEntry(id: second.id!)
        XCTAssertNil(try db.mealSlots().slot(.lunch))
    }

    func testHiddenSlotGoesWhenItsLastDrinkLeaves() throws {
        let moved = try db.addDrink(
            date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .lunch)
        XCTAssertEqual(try db.removeSlot(.lunch), .hidden)
        try db.updateDrink(id: moved.id!, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: nil)
        XCTAssertNil(try db.mealSlots().slot(.lunch))

        let deleted = try db.addDrink(
            date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .dinner)
        XCTAssertEqual(try db.removeSlot(.dinner), .hidden)
        try db.deleteDrink(id: deleted.id!)
        XCTAssertNil(try db.mealSlots().slot(.dinner))
    }

    func testHiddenSlotWithADrinkIsKeptWhenItsLastEntryGoes() throws {
        let entry = try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .lunch)
        try db.removeSlot(.lunch)
        try db.deleteEntry(id: entry.id!)
        XCTAssertEqual(try db.mealSlots().slot(.lunch)?.hidden, true)
    }

    /// A drink with no slot has a NULL slot. `NOT IN` a list holding a NULL
    /// is never true, so the cleanup must leave such drinks out.
    func testUnusedHiddenSlotIsDeletedWhileADrinkHasNoSlot() throws {
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        let entry = try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        try db.removeSlot(.lunch)
        try db.deleteEntry(id: entry.id!)
        XCTAssertNil(try db.mealSlots().slot(.lunch))
    }

    func testHiddenSlotIsDeletedWhenItsLastEntryMoves() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        let moved = try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        let edited = try db.quickAdd(kcal: 100, date: day, slot: .dinner)
        let amount = try db.logFood(foodID: food.id!, date: day, slot: .snacks, quantity: 100, unit: .base)
        try db.removeSlot(.lunch)
        try db.removeSlot(.dinner)
        try db.removeSlot(.snacks)

        try db.moveEntry(id: moved.id!, to: .breakfast)
        try db.updateQuickAdd(id: edited.id!, kcal: 150, slot: .breakfast)
        try db.updateEntry(id: amount.id!, quantity: 50, unit: .base, slot: .breakfast)
        XCTAssertEqual(try slotList().map(\.slot), [.breakfast])
    }

    func testEditingAnEntryWithoutASlotKeepsItsHiddenSlot() throws {
        let entry = try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        try db.removeSlot(.lunch)
        try db.updateQuickAdd(id: entry.id!, kcal: 150)
        try db.updateQuickAdd(id: entry.id!, kcal: 160, slot: .lunch)
        XCTAssertEqual(try db.mealSlots().slot(.lunch)?.hidden, true)
    }

    func testTheLastVisibleSlotCantBeRemoved() throws {
        try db.removeSlot(.breakfast)
        try db.removeSlot(.lunch)
        try db.removeSlot(.dinner)
        assertSlotError(.lastVisibleSlot) { try db.removeSlot(.snacks) }
        XCTAssertEqual(try db.mealSlots().visible.map(\.slot), [.snacks])
    }

    func testUnknownSlotsAreRefused() throws {
        let unknown = Slot(rawValue: "nope")
        assertSlotError(.notFound) { try db.renameSlot(unknown, name: "X") }
        assertSlotError(.notFound) { try db.removeSlot(unknown) }
        assertSlotError(.notFound) { try db.restoreSlot(unknown) }
        assertSlotError(.notFound) { try db.deleteRemovedSlot(unknown) }
        // The foreign key refuses an entry in a slot that doesn't exist.
        XCTAssertThrowsError(try db.quickAdd(kcal: 100, date: day, slot: unknown)) {
            XCTAssertEqual(($0 as? DatabaseError)?.extendedResultCode, .SQLITE_CONSTRAINT_FOREIGNKEY)
        }
        XCTAssertEqual(try db.reader.read { try LogEntry.fetchCount($0) }, 0)
    }

    func testDeletingARemovedSlotDeletesItsEntriesOnly() throws {
        let food = try db.saveFood(appleDraft(), id: nil)
        try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        try db.quickAdd(kcal: 200, date: day.adding(days: 1), slot: .lunch)
        try db.logFood(foodID: food.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
        let dinner = try db.quickAdd(kcal: 300, date: day, slot: .dinner)
        let drink = try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        let lunchDrink = try db.addDrink(
            date: day, type: .wine, subtype: "red", abv: 12, volume: 142, count: 1, slot: .lunch)
        let dinnerDrink = try db.addDrink(
            date: day, type: .wine, subtype: "white", abv: 12, volume: 142, count: 1, slot: .dinner)
        try db.removeSlot(.lunch)

        XCTAssertEqual(try db.deleteRemovedSlot(.lunch), 4, "3 entries and 1 drink")
        XCTAssertNil(try db.mealSlots().slot(.lunch))
        XCTAssertEqual(try db.reader.read { try LogEntry.filter(Column("slot") == "lunch").fetchCount($0) }, 0)
        XCTAssertEqual(try self.entry(dinner.id!).kcal, 300)
        XCTAssertNotNil(try db.reader.read { try Food.fetchOne($0, key: food.id!) })
        XCTAssertNil(try db.reader.read { try DrinkEntry.fetchOne($0, key: lunchDrink.id!) })
        XCTAssertNotNil(try db.reader.read { try DrinkEntry.fetchOne($0, key: drink.id!) })
        XCTAssertEqual(try self.drink(dinnerDrink.id!).slot, .dinner)

        // The name is free again: adding it makes a new slot, not a restore.
        let added = try db.addSlot(name: "Lunch")
        XCTAssertNotEqual(added.slot, .lunch)
        XCTAssertFalse(added.hidden)
    }

    func testDeletingAVisibleSlotIsRefused() throws {
        let entry = try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        assertSlotError(.slotNotRemoved) { try db.deleteRemovedSlot(.lunch) }
        XCTAssertEqual(try db.mealSlots().slot(.lunch)?.hidden, false)
        XCTAssertEqual(try self.entry(entry.id!).slot, .lunch)
    }

    func testSlotUsageCountsEntriesAndDays() throws {
        try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        try db.quickAdd(kcal: 100, date: day.adding(days: 1), slot: .lunch)
        try db.quickAdd(kcal: 100, date: day, slot: .dinner)
        XCTAssertEqual(try db.slotUsage(.lunch), .init(entries: 3, days: 2))
        XCTAssertEqual(try db.slotUsage(.breakfast), .init(entries: 0, days: 0))

        // A drink on a third day adds an entry and a day; one on a day
        // already counted adds only an entry. A drink with no slot adds none.
        try db.addDrink(
            date: day.adding(days: 2), type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .lunch)
        XCTAssertEqual(try db.slotUsage(.lunch), .init(entries: 4, days: 3))
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .lunch)
        try db.addDrink(date: day.adding(days: 5), type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        XCTAssertEqual(try db.slotUsage(.lunch), .init(entries: 5, days: 3))
    }

    // MARK: Listed foods (v7)

    private func isListed(_ id: Int64?) throws -> Bool {
        try XCTUnwrap(db.reader.read { try Food.fetchOne($0, key: XCTUnwrap(id)) }).listed
    }

    /// v7 lists `manual` foods and foods in a meal or recipe; the rest go to
    /// Logged foods.
    func testV7ListsManualFoodsAndMealItems() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v6")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO food (id, name, source, cnf_id, barcode, basis, kcal, created_at, updated_at) VALUES
                    (1, 'Muffin', 'manual', NULL, NULL, 'g', 300, 0, 0),
                    (2, 'Oats', 'cnf', 10, NULL, 'g', 380, 0, 0),
                    (3, 'Apple', 'cnf', 11, NULL, 'g', 52, 0, 0),
                    (4, 'Bar', 'off', NULL, '0012345678905', 'g', 450, 0, 0);
                INSERT INTO meal (id, name, created_at, updated_at) VALUES (1, 'Breakfast', 0, 0);
                INSERT INTO meal_item (meal_id, food_id, quantity, unit, basis, sort_order)
                    VALUES (1, 2, 40, 'base', 'g', 0);
                """)
        }
        // Up to v7 only: v10 moves CNF and Open Food Facts foods back out.
        try Migrations.migrator.migrate(queue, upTo: "v7")
        let listed = try queue.read { try Bool.fetchAll($0, sql: "SELECT listed FROM food ORDER BY id") }
        XCTAssertEqual(listed, [true, true, false, false])
        XCTAssertThrowsError(try queue.write { try $0.execute(sql: "UPDATE food SET listed = 2 WHERE id = 1") }) {
            XCTAssertEqual(($0 as? DatabaseError)?.resultCode, .SQLITE_CONSTRAINT)
        }
    }

    func testSaveFoodSetsListedOnlyWhenInserting() throws {
        XCTAssertFalse(try isListed(db.saveFood(appleDraft(), id: nil).id), "unlisted by default")
        let bar = try db.saveFood(barDraft(), id: nil, listed: true)
        XCTAssertTrue(try isListed(bar.id))

        var draft = barDraft()
        draft.name = "Granola bar, chewy"
        try db.saveFood(draft, id: bar.id!)
        XCTAssertTrue(try isListed(bar.id), "an update keeps the stored value")
    }

    func testSetFoodListedRoundTripsAndKeepsUpdatedAt() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        try db.setFoodListed(id: apple.id!, listed: true)
        XCTAssertTrue(try isListed(apple.id))
        try db.setFoodListed(id: apple.id!, listed: false)
        XCTAssertFalse(try isListed(apple.id))
        let stored = try XCTUnwrap(db.reader.read { try Food.fetchOne($0, key: apple.id!) })
        XCTAssertEqual(stored.updatedAt, apple.updatedAt)

        XCTAssertThrowsError(try db.setFoodListed(id: 999, listed: true)) {
            guard case .notFound = $0 as? AppDatabaseError else { return XCTFail("\($0)") }
        }
    }

    /// Since v10, a meal or recipe never moves a food between the Foods tab
    /// and Logged foods.
    func testAddingToAMealOrRecipeKeepsTheFoodWhereItIs() throws {
        let apple = try db.saveFood(appleDraft(), id: nil)
        let bar = try db.saveFood(barDraft(), id: nil, listed: true)
        let snack = try db.createMeal(name: "Snack")
        try db.addMealItem(mealID: snack.id!, foodID: apple.id!, quantity: 1, unit: medium)
        try db.addMealItem(mealID: snack.id!, foodID: bar.id!, quantity: 1, unit: .serving)
        XCTAssertFalse(try isListed(apple.id), "addMealItem, unlisted")
        XCTAssertTrue(try isListed(bar.id), "addMealItem, listed")

        try db.createRecipe(name: "Crumble", fromMealID: snack.id!)
        XCTAssertFalse(try isListed(apple.id), "createRecipe(fromMealID:), unlisted")
        XCTAssertTrue(try isListed(bar.id), "createRecipe(fromMealID:), listed")

        try db.logFood(foodID: apple.id!, date: day, slot: .lunch, quantity: 1, unit: medium)
        try db.logFood(foodID: bar.id!, date: day, slot: .lunch, quantity: 1, unit: .serving)
        try db.saveSlotAsMeal(name: "Lunch", date: day, slot: .lunch)
        XCTAssertFalse(try isListed(apple.id), "saveSlotAsMeal, unlisted")
        XCTAssertTrue(try isListed(bar.id), "saveSlotAsMeal, listed")
    }

    // MARK: Only typed foods listed (v10)

    func testV10MovesSearchedAndRestaurantFoodsToLogged() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v9")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO food (id, name, brand, source, cnf_id, barcode, basis, kcal, created_at, updated_at, listed)
                VALUES
                    (1, 'Chili', NULL, 'manual', NULL, NULL, 'g', 120, 0, 0, 1),
                    (2, 'Pizza Sauce', 'Domino''s', 'manual', NULL, NULL, 'g', 80, 0, 0, 1),
                    (3, 'Chana Masala', 'Homemade', 'manual', NULL, NULL, 'g', 150, 0, 0, 1),
                    (4, 'Oats', NULL, 'cnf', 10, NULL, 'g', 380, 0, 0, 1),
                    (5, 'Bar', 'Kashi', 'off', NULL, '0012345678905', 'g', 450, 0, 0, 1),
                    (6, 'Toast', NULL, 'manual', NULL, NULL, 'g', 260, 0, 0, 0);
                """)
        }
        try Migrations.migrator.migrate(queue, upTo: "v10")
        let listed = try queue.read { try Bool.fetchAll($0, sql: "SELECT listed FROM food ORDER BY id") }
        XCTAssertEqual(listed, [true, false, true, false, false, false])
    }

    // MARK: Nutrients (v8)

    func testV8AddsNutrientColumnsThatStartUnknownAndRefuseNegatives() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator.migrate(queue, upTo: "v7")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO food (id, name, source, basis, kcal, created_at, updated_at)
                    VALUES (1, 'Muffin', 'manual', 'g', 300, 0, 0);
                """)
        }
        try Migrations.migrator.migrate(queue)
        for table in ["food", "log_entry"] {
            let columns = try queue.read { try $0.columns(in: table).map(\.name) }
            for field in NutrientField.allCases {
                XCTAssertTrue(columns.contains(field.rawValue), "\(table).\(field.rawValue)")
            }
        }
        XCTAssertEqual(try queue.read { try Bool.fetchOne($0, sql: "SELECT sodium IS NULL FROM food WHERE id = 1") }, true)
        XCTAssertThrowsError(try queue.write { try $0.execute(sql: "UPDATE food SET iron = -1 WHERE id = 1") }) {
            XCTAssertEqual(($0 as? DatabaseError)?.resultCode, .SQLITE_CONSTRAINT)
        }
    }

    func testSavedNutrientsAreCopiedIntoEntries() throws {
        var draft = appleDraft()
        draft.per100OrServing.sodium = 1
        draft.per100OrServing.fibre = 2.4
        draft.per100OrServing.vitaminB12 = 0.6
        let food = try db.saveFood(draft, id: nil)
        XCTAssertEqual(food.sodium, 1)
        // The snake-case strategy names the column `vitamin_b12`.
        XCTAssertEqual(
            try db.reader.read { try Double.fetchOne($0, sql: "SELECT vitamin_b12 FROM food WHERE id = ?", arguments: [food.id]) },
            0.6)
        let logged = try db.logFood(foodID: food.id!, date: day, slot: .lunch, quantity: 200, unit: .base)
        let stored = try entry(logged.id!)
        XCTAssertEqual(stored.sodium, 1)
        XCTAssertEqual(stored.fibre, 2.4)
        XCTAssertNil(stored.iron)
        XCTAssertEqual(stored.vitaminB12, 0.6)
        XCTAssertEqual(stored.totals.fibre, 4.8)
        XCTAssertNil(try entry(db.quickAdd(kcal: 100, date: day, slot: .lunch).id!).sodium)
    }

    /// A small offline Open Food Facts file with the nutrient columns, in g.
    private func offline(barcode: String, quantity: String?, sodiumGrams: Double) throws -> OFFDatabase {
        let path = FileManager.default.temporaryDirectory
            .appending(path: "off-\(UUID().uuidString).sqlite").path(percentEncoded: false)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        let queue = try DatabaseQueue(path: path)
        try queue.write { db in
            try db.execute(sql: """
                CREATE TABLE off_product(
                    id INTEGER PRIMARY KEY, barcode TEXT NOT NULL UNIQUE, name TEXT NOT NULL, brands TEXT,
                    quantity TEXT, serving_size TEXT, serving_quantity REAL, kcal_100 REAL, kj_100 REAL,
                    protein_100 REAL, fat_100 REAL, carbs_100 REAL, satfat_100 REAL, transfat_100 REAL,
                    cholesterol_100 REAL, sodium_100 REAL, fiber_100 REAL, sugars_100 REAL, potassium_100 REAL,
                    calcium_100 REAL, iron_100 REAL);
                """)
            try db.execute(
                sql: "INSERT INTO off_product(barcode, name, quantity, kcal_100, sodium_100) VALUES (?, 'Soup', ?, 40, ?)",
                arguments: [barcode, quantity, sodiumGrams])
        }
        try queue.close()
        return try OFFDatabase(path: path)
    }

    private func offDraft(barcode: String, basis: Basis) -> FoodDraft {
        FoodDraft(
            name: "Soup", brand: nil, source: .off, barcode: barcode, cnfID: nil, basis: basis, servingLabel: nil,
            per100OrServing: Nutrients(kcal: 40, protein: 1, fat: 1, carbs: 6))
    }

    private func food(_ id: Int64?) throws -> Food {
        try XCTUnwrap(db.reader.read { try Food.fetchOne($0, key: XCTUnwrap(id)) })
    }

    /// CNF 1696, "Apple, raw, with skin": sodium 1 mg and fibre 1.9 g per 100 g.
    func testFillNutrientsFillsOnlyRowsItCanAndOnlyOnce() throws {
        let cnf = try XCTUnwrap(CNFDatabase.openBundled())
        var cnfApple = appleDraft()
        cnfApple.cnfID = 1696
        let apple = try db.saveFood(cnfApple, id: nil)
        let appleEntry = try db.logFood(foodID: apple.id!, date: day, slot: .lunch, quantity: 100, unit: .base)

        // A row with one value already set is left alone.
        var typedDraft = cnfApple
        typedDraft.cnfID = 1697
        typedDraft.name = "Typed apple"
        typedDraft.per100OrServing.sodium = 5
        let typed = try db.saveFood(typedDraft, id: nil)

        // A per-serving row isn't per 100 g, so CNF's values don't fit it.
        var servingDraft = barDraft()
        servingDraft.cnfID = 1698
        servingDraft.barcode = nil
        let serving = try db.saveFood(servingDraft, id: nil)

        // Open Food Facts: the g row matches the product's basis; the ml one doesn't.
        let soup = try db.saveFood(offDraft(barcode: "0061077771217", basis: .g), id: nil)
        let off = try offline(barcode: "0061077771217", quantity: "540 g", sodiumGrams: 0.3)
        let drinkDraft = offDraft(barcode: "0061077771217", basis: .ml)
        let drink = try db.saveFood(FoodDraft(
            name: "Soup drink", brand: nil, source: .off, barcode: nil, cnfID: nil, basis: .ml,
            servingLabel: nil, per100OrServing: drinkDraft.per100OrServing), id: nil)
        let drinkEntry = try db.reader.read { db -> LogEntry in
            var copy = try XCTUnwrap(try LogEntry.fetchOne(db, key: appleEntry.id!))
            copy.id = nil
            copy.foodId = drink.id
            copy.source = .off
            copy.cnfId = nil
            copy.barcode = "0061077771217"
            copy.basis = .ml
            return copy
        }
        let mlEntry = try db.writer.write { db -> LogEntry in
            var inserted = drinkEntry
            try inserted.insert(db)
            return inserted
        }

        // A recipe made from the apple is worked out again.
        let recipe = try db.createRecipe(name: "Apple sauce")
        try db.addMealItem(mealID: recipe.id!, foodID: apple.id!, quantity: 200, unit: .base)
        XCTAssertNil(try food(recipe.recipeFoodId).sodium)

        XCTAssertEqual(try db.fillNutrients(cnf: cnf, off: off), 3)
        XCTAssertEqual(try food(apple.id).sodium, 1)
        XCTAssertEqual(try food(apple.id).fibre, 1.9)
        XCTAssertEqual(try food(apple.id).kcal, apple.kcal, "only the 9 are written")
        XCTAssertEqual(try entry(appleEntry.id!).fibre, 1.9)
        XCTAssertEqual(try food(typed.id).sodium, 5)
        XCTAssertNil(try food(typed.id).fibre)
        XCTAssertNil(try food(serving.id).sodium)
        XCTAssertEqual(try XCTUnwrap(try food(soup.id).sodium), 300, accuracy: 1e-9)
        XCTAssertNil(try entry(mlEntry.id!).sodium)
        XCTAssertEqual(try XCTUnwrap(try food(recipe.recipeFoodId).sodium), 2, accuracy: 1e-9)

        XCTAssertEqual(try db.fillNutrients(cnf: cnf, off: off), 0)
    }

    /// Before v8 an ingredient with unknown carbs made the recipe's carbs
    /// unknown. The fill-in works such recipes out again under the v8 rule
    /// (unknown adds 0), even with no bundled files, and leaves a recipe
    /// whose values don't change untouched.
    func testFillNutrientsRecomputesRecipesSavedBeforeV8() throws {
        let bar = try db.saveFood(barDraft(), id: nil)
        var appleDraft = appleDraft()
        appleDraft.source = .manual
        appleDraft.cnfID = nil
        let apple = try db.saveFood(appleDraft, id: nil)
        let recipe = try db.createRecipe(name: "Crumble")
        try db.addMealItem(mealID: recipe.id!, foodID: bar.id!, quantity: 2, unit: .serving)
        try db.addMealItem(mealID: recipe.id!, foodID: apple.id!, quantity: 100, unit: .base)
        XCTAssertEqual(try food(recipe.recipeFoodId).carbs, 58)
        try db.writer.write {
            try $0.execute(
                sql: "UPDATE food SET carbs = NULL, updated_at = 1 WHERE id = ?", arguments: [recipe.recipeFoodId])
        }

        XCTAssertEqual(try db.fillNutrients(cnf: nil, off: nil), 0, "no food or entry is filled")
        let refreshed = try food(recipe.recipeFoodId)
        XCTAssertEqual(refreshed.carbs, 58)
        XCTAssertNotEqual(refreshed.updatedAt, 1)

        try db.writer.write {
            try $0.execute(sql: "UPDATE food SET updated_at = 1 WHERE id = ?", arguments: [recipe.recipeFoodId])
        }
        try db.fillNutrients(cnf: nil, off: nil)
        XCTAssertEqual(try food(recipe.recipeFoodId).updatedAt, 1, "unchanged values aren't written")
    }

    /// Rows whose source has nothing for them stay unknown, and are tried
    /// again on the next run.
    func testFillNutrientsSkipsRowsItHasNoValuesFor() throws {
        var missingCNF = appleDraft()
        missingCNF.cnfID = -5
        let unknownCode = try db.saveFood(missingCNF, id: nil)
        let notOffline = try db.saveFood(offDraft(barcode: "0061077771217", basis: .g), id: nil)
        let off = try offline(barcode: "0068100084245", quantity: "500 g", sodiumGrams: 0.4)

        XCTAssertEqual(try db.fillNutrients(cnf: nil, off: off), 0, "no CNF file: CNF rows are skipped")
        XCTAssertEqual(try db.fillNutrients(cnf: XCTUnwrap(CNFDatabase.openBundled()), off: off), 0)
        XCTAssertNil(try food(unknownCode.id).sodium)
        XCTAssertNil(try food(notOffline.id).sodium)
    }

    func testApplicationIDIsSet() throws {
        XCTAssertEqual(try db.reader.read { try Int32.fetchOne($0, sql: "PRAGMA application_id") }, 0x4341_4C54)
    }
}
