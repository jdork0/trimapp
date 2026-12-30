import GRDB
import XCTest
@testable import Trim

final class EverydayMealTests: XCTestCase {
    private var db: AppDatabase!
    private let day = LocalDate(year: 2026, month: 12, day: 7)

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
    }

    // MARK: Helpers

    private func food(_ name: String, kcal: Double = 100, basis: Basis = .g, id: Int64? = nil) throws -> Int64 {
        try db.saveFood(FoodDraft(
            name: name, brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: basis,
            servingLabel: nil, per100OrServing: Nutrients(kcal: kcal, protein: 1, fat: 1, carbs: 1)), id: id).id!
    }

    /// Makes a list for `slot` on `day` through Settings' functions.
    private func makeList(_ foods: [Int64], slot: Slot = .breakfast) throws {
        let mealID = try db.everydayMealID(slot: slot, today: day)
        for food in foods {
            try db.addMealItem(mealID: mealID, foodID: food, quantity: 50, unit: .base)
        }
    }

    private func entries(_ date: LocalDate, _ slot: Slot = .breakfast) throws -> [LogEntry] {
        try db.reader.read { try DayRequest(date: date).fetch($0) }.entries(in: slot)
    }

    private func names(_ date: LocalDate, _ slot: Slot = .breakfast) throws -> [String] {
        try entries(date, slot).map(\.name)
    }

    private func lists() throws -> [EverydayMeal] {
        try db.reader.read { try EverydayMealsRequest().fetch($0) }
    }

    private func list(_ slot: Slot = .breakfast) throws -> EverydayMeal {
        try XCTUnwrap(lists().first { $0.id == slot })
    }

    private func entryCount() throws -> Int {
        try db.reader.read { try LogEntry.fetchCount($0) }
    }

    private func handledCount() throws -> Int {
        try db.reader.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM everyday_day") ?? 0 }
    }

    // MARK: Saving from the Day screen

    func testSavingASlotAddsItsFoodsFromTomorrow() throws {
        let oats = try food("Oats"), milk = try food("Milk")
        try db.logFood(foodID: oats, date: day, slot: .breakfast, quantity: 40, unit: .base)
        try db.logFood(foodID: milk, date: day, slot: .breakfast, quantity: 250, unit: .base)
        try db.quickAdd(kcal: 90, date: day, slot: .breakfast)
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .breakfast)

        XCTAssertEqual(try db.saveSlotAsEveryday(date: day, slot: .breakfast, today: day), 2)
        try db.addEverydayMeals(today: day)
        XCTAssertEqual(try entries(day).count, 3, "nothing is added today")

        let tomorrow = day.adding(days: 1)
        try db.addEverydayMeals(today: tomorrow)
        XCTAssertEqual(try names(tomorrow), ["Oats", "Milk"])
        XCTAssertEqual(try entries(tomorrow).map(\.quantity), [40, 250])
        XCTAssertEqual(try names(tomorrow, .lunch), [])
    }

    func testSavingNothingKeepsTheOldList() throws {
        try makeList([food("Oats")])
        try db.quickAdd(kcal: 90, date: day, slot: .breakfast)
        XCTAssertThrowsError(try db.saveSlotAsEveryday(date: day, slot: .breakfast, today: day)) {
            XCTAssertEqual($0 as? AppDatabaseError, .nothingToSave)
        }
        XCTAssertEqual(try list().items.map(\.food.name), ["Oats"])
        XCTAssertThrowsError(try db.saveSlotAsEveryday(date: day, slot: .lunch, today: day))
        XCTAssertNil(try list(.lunch).detail, "a refused save makes no list")
    }

    func testSavingAgainReplacesTheFoodsAndKeepsTheSwitch() throws {
        try makeList([food("Oats")])
        try db.setFillsMissedDays(true, slot: .breakfast, today: day)
        try db.logFood(foodID: food("Toast"), date: day, slot: .breakfast, quantity: 1, unit: .base)
        XCTAssertTrue(try db.hasEverydayMeal(slot: .breakfast))
        try db.saveSlotAsEveryday(date: day, slot: .breakfast, today: day)

        XCTAssertEqual(try list().items.map(\.food.name), ["Toast"])
        XCTAssertTrue(try list().fillsMissedDays)
        XCTAssertEqual(try db.reader.read { try Meal.fetchCount($0) }, 1)
    }

    // MARK: Once a day

    func testADayIsHandledOnce() throws {
        try makeList([food("Oats")])
        let tomorrow = day.adding(days: 1)
        try db.addEverydayMeals(today: tomorrow)
        try db.addEverydayMeals(today: tomorrow)
        XCTAssertEqual(try names(tomorrow), ["Oats"])

        try db.deleteEntry(id: XCTUnwrap(entries(tomorrow).first?.id))
        try db.addEverydayMeals(today: tomorrow)
        XCTAssertEqual(try names(tomorrow), [], "a deleted entry stays deleted")
    }

    func testAFoodAlreadyLoggedThereIsntDoubled() throws {
        let oats = try food("Oats"), milk = try food("Milk")
        let tomorrow = day.adding(days: 1)
        // Saved from tomorrow's page, where the foods already are.
        try db.logFood(foodID: oats, date: tomorrow, slot: .breakfast, quantity: 40, unit: .base)
        try db.logFood(foodID: milk, date: tomorrow, slot: .breakfast, quantity: 250, unit: .base)
        try db.saveSlotAsEveryday(date: tomorrow, slot: .breakfast, today: day)
        // One of them copied two days ahead.
        let after = day.adding(days: 2)
        try db.copySlot(
            from: (tomorrow, .breakfast), to: (after, .breakfast),
            only: [XCTUnwrap(entries(tomorrow).first).slotItemID])

        try db.addEverydayMeals(today: tomorrow)
        XCTAssertEqual(try names(tomorrow), ["Oats", "Milk"])
        try db.addEverydayMeals(today: after)
        XCTAssertEqual(try names(after), ["Oats", "Milk"])
    }

    func testAFoodInAnotherSlotDoesntCountAsLogged() throws {
        let oats = try food("Oats")
        try makeList([oats])
        let tomorrow = day.adding(days: 1)
        try db.logFood(foodID: oats, date: tomorrow, slot: .lunch, quantity: 40, unit: .base)
        try db.addEverydayMeals(today: tomorrow)
        XCTAssertEqual(try names(tomorrow), ["Oats"])
    }

    func testAFoodTwiceInTheListIsAddedTwice() throws {
        let coffee = try food("Coffee")
        try makeList([coffee, coffee])
        try db.addEverydayMeals(today: day.adding(days: 1))
        XCTAssertEqual(try names(day.adding(days: 1)), ["Coffee", "Coffee"])
    }

    // MARK: Missed days

    func testMissedDaysStayEmptyWithTheSwitchOff() throws {
        try makeList([food("Oats")])
        try db.addEverydayMeals(today: day.adding(days: 4))
        XCTAssertEqual(try entryCount(), 1)
        XCTAssertEqual(try names(day.adding(days: 4)), ["Oats"])

        // Turned on afterwards, it leaves those days alone.
        try db.setFillsMissedDays(true, slot: .breakfast, today: day.adding(days: 4))
        try db.addEverydayMeals(today: day.adding(days: 5))
        XCTAssertEqual(try entryCount(), 2)
    }

    func testMissedDaysAreFilledInPerSlot() throws {
        let oats = try food("Oats")
        try makeList([oats])
        try makeList([oats], slot: .lunch)
        try db.setFillsMissedDays(true, slot: .breakfast, today: day)
        let today = day.adding(days: 4)
        try db.addEverydayMeals(today: today)

        XCTAssertEqual(try names(day), [], "the day the list was made")
        for offset in 1...4 {
            XCTAssertEqual(try names(day.adding(days: offset)), ["Oats"])
        }
        XCTAssertEqual(try names(day.adding(days: 3), .lunch), [])
        XCTAssertEqual(try names(today, .lunch), ["Oats"])

        let week = try db.reader.read { try WeekRequest(weekContaining: today, today: today).fetch($0) }.summary
        XCTAssertEqual(week.countedDays, 4)
        XCTAssertEqual(try XCTUnwrap(week.avgFoodKcal), (4 * 50 + 50) / 4, accuracy: 1e-9)
    }

    func testALongGapFillsInOnly31Days() throws {
        try makeList([food("Oats")])
        try db.setFillsMissedDays(true, slot: .breakfast, today: day)
        let today = day.adding(days: 100)
        try db.addEverydayMeals(today: today)
        XCTAssertEqual(try entryCount(), 32, "today and 31 missed days")
        XCTAssertEqual(try names(today.adding(days: -31)), ["Oats"])
        XCTAssertEqual(try names(today.adding(days: -32)), [])
    }

    // MARK: Clock and time zone

    func testAClockSetAheadDoesntBlockTheNextDay() throws {
        for fills in [false, true] {
            db = try AppDatabase.inMemory()
            try makeList([food("Oats")])
            try db.setFillsMissedDays(fills, slot: .breakfast, today: day)
            try db.addEverydayMeals(today: day.adding(days: 150))
            try db.addEverydayMeals(today: day.adding(days: 1))
            XCTAssertEqual(try names(day.adding(days: 1)), ["Oats"], "switch \(fills)")
        }
    }

    func testDaysHandledByAClockSetAheadComeBack() throws {
        for fills in [false, true] {
            db = try AppDatabase.inMemory()
            try makeList([food("Oats")])
            try db.setFillsMissedDays(fills, slot: .breakfast, today: day)
            try db.addEverydayMeals(today: day.adding(days: 10))
            // The clock is corrected the same day.
            try db.addEverydayMeals(today: day)
            // Tomorrow stays handled, so the switch-off list misses that one day.
            for offset in 1...11 { try db.addEverydayMeals(today: day.adding(days: offset)) }
            for offset in 1...11 {
                let expected = offset == 1 && !fills ? [] : ["Oats"]
                XCTAssertEqual(try names(day.adding(days: offset)), expected, "day \(offset), switch \(fills)")
            }
        }
    }

    func testAListMadeWithTheClockAheadStartsTomorrow() throws {
        try makeList([food("Oats")])
        let real = day.adding(days: -10)
        try db.addEverydayMeals(today: real)
        XCTAssertEqual(try entryCount(), 0)
        try db.addEverydayMeals(today: real.adding(days: 1))
        XCTAssertEqual(try names(real.adding(days: 1)), ["Oats"])
        XCTAssertEqual(try entryCount(), 1)
    }

    func testMovingBackAddsNothing() throws {
        try makeList([food("Oats")])
        try db.setFillsMissedDays(true, slot: .breakfast, today: day)
        try db.addEverydayMeals(today: day.adding(days: -1))
        try db.addEverydayMeals(today: day)
        XCTAssertEqual(try entryCount(), 0, "before the list was made")

        try db.addEverydayMeals(today: day.adding(days: 2))
        try db.addEverydayMeals(today: day.adding(days: 1))
        try db.addEverydayMeals(today: day.adding(days: 2))
        XCTAssertEqual(try entryCount(), 2, "one for each day")
    }

    // MARK: Lists

    func testUnavailableItemsAreLeftOut() throws {
        let oats = try food("Oats"), bar = try food("Bar"), last = try food("Milk")
        let recipe = try db.createRecipe(name: "Soup")
        let mealID = try db.everydayMealID(slot: .breakfast, today: day)
        try makeList([oats, bar])
        try db.addMealItem(mealID: mealID, foodID: XCTUnwrap(recipe.recipeFoodId), quantity: 1, unit: .serving)
        try makeList([last])
        // Bar is now per serving, so 50 g no longer fits it.
        _ = try food("Bar", basis: .serving, id: bar)

        XCTAssertEqual(try list().items.map(\.isAvailable), [true, false, false, true])
        try db.addEverydayMeals(today: day.adding(days: 1))
        XCTAssertEqual(try names(day.adding(days: 1)), ["Oats", "Milk"])
    }

    func testFoodsAddedLaterStartTomorrow() throws {
        let mealID = try db.everydayMealID(slot: .breakfast, today: day)
        try db.addEverydayMeals(today: day.adding(days: 1))
        XCTAssertEqual(try entryCount(), 0, "an empty list adds nothing")

        // Added on the second day, whose empty list was already handled.
        try db.addMealItem(mealID: mealID, foodID: food("Oats"), quantity: 50, unit: .base)
        try db.addEverydayMeals(today: day.adding(days: 1))
        XCTAssertEqual(try entryCount(), 0)
        try db.addEverydayMeals(today: day.adding(days: 2))
        XCTAssertEqual(try names(day.adding(days: 2)), ["Oats"])
    }

    func testNewValuesCountFromTheNextDay() throws {
        let oats = try food("Oats", kcal: 100)
        try makeList([oats])
        try db.addEverydayMeals(today: day.adding(days: 1))
        _ = try food("Oats", kcal: 200, id: oats)
        try db.addEverydayMeals(today: day.adding(days: 2))
        XCTAssertEqual(try entries(day.adding(days: 1)).map(\.totals.kcal), [50])
        XCTAssertEqual(try entries(day.adding(days: 2)).map(\.totals.kcal), [100])
    }

    func testDeletingAFoodTakesItOffTheList() throws {
        let oats = try food("Oats")
        try makeList([oats, food("Milk")])
        XCTAssertTrue(try db.isInEverydayMeal(foodID: oats))
        try db.deleteFood(id: oats)
        XCTAssertFalse(try db.isInEverydayMeal(foodID: oats))
        try db.addEverydayMeals(today: day.adding(days: 1))
        XCTAssertEqual(try names(day.adding(days: 1)), ["Milk"])
    }

    func testListsArentSavedMeals() throws {
        let oats = try food("Oats")
        try makeList([oats])
        XCTAssertEqual(try db.reader.read { try MealsListRequest(query: "").fetch($0) }, [])
        XCTAssertEqual(try db.mealCount(usingFoodID: oats), 0)
        let stored = try XCTUnwrap(list().detail?.meal.name)
        XCTAssertFalse(try db.hasGroup(named: stored, isRecipe: false))

        let saved = try db.createMeal(name: "Porridge")
        try db.addMealItem(mealID: saved.id!, foodID: oats, quantity: 50, unit: .base)
        XCTAssertFalse(try db.isInEverydayMeal(foodID: food("Milk")))
        XCTAssertEqual(try db.mealCount(usingFoodID: oats), 1)
        XCTAssertEqual(try lists().map(\.slot.name), ["Breakfast", "Lunch", "Dinner", "Snacks"])
        XCTAssertEqual(try lists().map(\.items.count), [1, 0, 0, 0])
    }

    // MARK: Slots

    func testAHiddenSlotAddsNothingUntilRestored() throws {
        try makeList([food("Oats")])
        try db.setFillsMissedDays(true, slot: .breakfast, today: day)
        // No entries: the list alone keeps the slot.
        XCTAssertEqual(try db.removeSlot(.breakfast), .hidden)
        XCTAssertFalse(try lists().contains { $0.id == .breakfast })
        try db.addEverydayMeals(today: day.adding(days: 3))
        XCTAssertEqual(try entryCount(), 0)

        try db.restoreSlot(.breakfast)
        try db.addEverydayMeals(today: day.adding(days: 4))
        XCTAssertEqual(try entryCount(), 1, "the days it was hidden stay empty")
        XCTAssertEqual(try names(day.adding(days: 4)), ["Oats"])
    }

    func testAHiddenSlotWithAListOutlivesItsLastEntry() throws {
        try makeList([food("Oats")])
        let entry = try db.quickAdd(kcal: 100, date: day, slot: .breakfast)
        try db.removeSlot(.breakfast)
        try db.deleteEntry(id: entry.id!)
        XCTAssertEqual(try db.mealSlots().hidden.map(\.slot), [.breakfast])

        XCTAssertEqual(try db.slotUsage(.breakfast), .init(entries: 0, days: 0, hasEverydayMeal: true))
        try db.deleteRemovedSlot(.breakfast)
        XCTAssertEqual(try db.reader.read { try Meal.fetchCount($0) }, 0)
        XCTAssertEqual(try handledCount(), 0)
        XCTAssertEqual(try db.reader.read { try Food.fetchCount($0) }, 1)
    }

    func testAHiddenSlotGoesWithItsLastEverydayFood() throws {
        let oats = try food("Oats"), milk = try food("Milk")
        let recipe = try db.createRecipe(name: "Porridge")
        try db.addMealItem(mealID: recipe.id!, foodID: milk, quantity: 50, unit: .base)
        let mealID = try db.everydayMealID(slot: .breakfast, today: day)
        try db.addMealItem(mealID: mealID, foodID: oats, quantity: 50, unit: .base)
        try db.addMealItem(mealID: mealID, foodID: recipe.recipeFoodId!, quantity: 1, unit: .serving)
        try makeList([oats], slot: .lunch)
        try db.removeSlot(.breakfast)
        try db.removeSlot(.lunch)

        try db.deleteFood(id: oats)
        XCTAssertEqual(try db.mealSlots().hidden.map(\.slot), [.breakfast], "the recipe is still in it")
        try db.deleteMeal(id: recipe.id!)
        XCTAssertEqual(try db.mealSlots().hidden.map(\.slot), [])
    }

    func testASlotWithAnEmptyListIsUnused() throws {
        _ = try db.everydayMealID(slot: .breakfast, today: day)
        XCTAssertEqual(try db.removeSlot(.breakfast), .deleted)
        XCTAssertEqual(try handledCount(), 0)
    }

    // MARK: Failure

    func testAFailureAddsAndMarksNothing() throws {
        try makeList([food("Oats")])
        try makeList([food("Soup")], slot: .lunch)
        let before = try handledCount()
        try db.writer.write {
            try $0.execute(sql: """
                CREATE TEMP TRIGGER refuse_soup BEFORE INSERT ON log_entry WHEN NEW.name = 'Soup'
                BEGIN SELECT RAISE(ABORT, 'refused'); END
                """)
        }
        XCTAssertThrowsError(try db.addEverydayMeals(today: day.adding(days: 1)))
        XCTAssertEqual(try entryCount(), 0)
        XCTAssertEqual(try handledCount(), before)

        try db.writer.write { try $0.execute(sql: "DROP TRIGGER refuse_soup") }
        try db.addEverydayMeals(today: day.adding(days: 1))
        XCTAssertEqual(try entryCount(), 2)
    }
}
