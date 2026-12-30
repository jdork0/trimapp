import GRDB
import GRDBQuery
import XCTest
@testable import Trim

final class RequestTests: XCTestCase {
    private var db: AppDatabase!
    private let day = LocalDate(year: 2026, month: 12, day: 8)
    private let utc = TimeZone(identifier: "UTC")!

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
    }

    // MARK: Helpers

    private func fetch<R: ValueObservationQueryable>(_ request: R) throws -> R.Value {
        try db.reader.read { try request.fetch($0) }
    }

    @discardableResult
    private func saveFood(
        _ name: String, cnfID: Int? = nil, portions: [PortionValue] = [],
        values: Nutrients = Nutrients(kcal: 100, protein: 1, fat: 1, carbs: 1)
    ) throws -> Food {
        try db.saveFood(FoodDraft(
            name: name, brand: nil, source: cnfID == nil ? .manual : .cnf, barcode: nil, cnfID: cnfID,
            basis: .g, servingLabel: nil, per100OrServing: values,
            portions: portions), id: nil)
    }

    private func setCreatedAt(_ entryID: Int64, _ time: Double) throws {
        try db.writer.write {
            try $0.execute(sql: "UPDATE log_entry SET created_at = ? WHERE id = ?", arguments: [time, entryID])
        }
    }

    // MARK: DayRequest

    func testDayRequestGroupsBySlotInCreationOrder() throws {
        let first = try db.quickAdd(kcal: 100, date: day, slot: .lunch)
        let second = try db.quickAdd(kcal: 200, date: day, slot: .lunch)
        let third = try db.quickAdd(kcal: 300, date: day, slot: .lunch)
        try db.quickAdd(kcal: 50, date: day, slot: .breakfast)
        try db.quickAdd(kcal: 999, date: day.adding(days: 1), slot: .lunch)
        // The first two share a created_at, so id breaks the tie; the third is older.
        try setCreatedAt(first.id!, 2000)
        try setCreatedAt(second.id!, 2000)
        try setCreatedAt(third.id!, 1000)
        try db.addExercise(date: day, description: "Run", kcal: 250)

        let data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.entries(in: .lunch).map(\.id), [third.id, first.id, second.id])
        XCTAssertEqual(data.entries(in: .breakfast).count, 1)
        XCTAssertTrue(data.entries(in: .dinner).isEmpty)
        XCTAssertEqual(data.totals.foodKcal, 650)
        XCTAssertEqual(data.totals.exerciseKcal, 250)
        XCTAssertEqual(data.settings, .defaults)
    }

    func testDayRequestListsAHiddenSlotOnlyOnDaysWithItsEntries() throws {
        try db.quickAdd(kcal: 300, date: day, slot: .lunch)
        try db.quickAdd(kcal: 100, date: day, slot: .dinner)
        XCTAssertEqual(try db.removeSlot(.lunch), .hidden)

        let withEntry = try fetch(DayRequest(date: day))
        // Hiding a slot moves it after the visible ones.
        XCTAssertEqual(withEntry.daySlots.map(\.slot), [.breakfast, .dinner, .snacks, .lunch])
        XCTAssertEqual(withEntry.daySlots.map(\.hidden), [false, false, false, true])
        XCTAssertEqual(withEntry.totals.foodKcal, 400)

        let without = try fetch(DayRequest(date: day.adding(days: 1)))
        XCTAssertEqual(without.daySlots.map(\.slot), [.breakfast, .dinner, .snacks])
    }

    func testDayRequestFollowsTheSlotOrder() throws {
        let brunch = try db.addSlot(name: "Brunch")
        try db.reorderSlots([.breakfast, brunch.slot, .lunch, .dinner, .snacks])
        let data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.daySlots.map(\.name), ["Breakfast", "Brunch", "Lunch", "Dinner", "Snacks"])
    }

    func testDayRequestIncludesDrinks() throws {
        try db.quickAdd(kcal: 300, date: day, slot: .lunch)
        let beer = try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 2)
        try db.addDrink(date: day.adding(days: 1), type: .wine, subtype: "red", abv: 12, volume: 142, count: 1)
        let data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.drinks.map(\.id), [beer.id])
        XCTAssertEqual(data.totals.foodKcal, 300 + beer.kcal, accuracy: 1e-9)
        XCTAssertEqual(data.totals.carbs, beer.carbs, accuracy: 1e-9)
        XCTAssertEqual(data.totals.standardDrinks, 2, accuracy: 0.001)
    }

    func testDayRequestSplitsDrinksBySlotAndCountsEachOnce() throws {
        let beer = try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        let wine = try db.addDrink(
            date: day, type: .wine, subtype: "red", abv: 12, volume: 142, count: 1, slot: .dinner)
        let data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.drinks.map(\.id), [beer.id, wine.id])
        XCTAssertEqual(data.drinks(in: .dinner).map(\.id), [wine.id])
        XCTAssertTrue(data.drinks(in: .lunch).isEmpty)
        XCTAssertEqual(data.drinksWithoutSlot.map(\.id), [beer.id])
        XCTAssertEqual(data.totals.foodKcal, beer.kcal + wine.kcal, accuracy: 1e-9)
        XCTAssertEqual(data.totals.carbs, beer.carbs + wine.carbs, accuracy: 1e-9)
        XCTAssertEqual(data.totals.standardDrinks, 2, accuracy: 0.01)
    }

    func testDayRequestListsAHiddenSlotWithOnlyADrink() throws {
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1, slot: .lunch)
        XCTAssertEqual(try db.removeSlot(.lunch), .hidden)
        let data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.daySlots.map(\.slot), [.breakfast, .dinner, .snacks, .lunch])
        XCTAssertEqual(try fetch(DayRequest(date: day.adding(days: 1))).daySlots.map(\.slot), [.breakfast, .dinner, .snacks])
    }

    // MARK: WeekRequest

    func testWeekRequestIncludesDrinks() throws {
        let beer = try db.addDrink(date: day.adding(days: -2), type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        try db.addDrink(date: day, type: .spirit, subtype: "straight", abv: 40, volume: 43, count: 2)
        try db.addDrink(date: day.adding(days: -7), type: .beer, subtype: "regular", abv: 5, volume: 341, count: 5)  // before the range
        let week = try fetch(WeekRequest(weekContaining: day, today: day)).summary
        XCTAssertEqual(week.rows[4].totals.foodKcal, beer.kcal, accuracy: 1e-9)
        XCTAssertEqual(week.countedDays, 2)
        XCTAssertEqual(week.totalStandardDrinks, 1 + 2 * 43 * 0.4 / 17.05, accuracy: 1e-9)
    }

    /// "7 days ago": the 7 days ending on the day asked for. A pre-logged day
    /// after today counts once it has food.
    func testWeekRequestReturnsSevenDaysAndCountsLoggedDaysAfterToday() throws {
        let end = day.adding(days: 2)
        try db.quickAdd(kcal: 999, date: day.adding(days: -7), slot: .lunch)  // before the range
        try db.quickAdd(kcal: 500, date: day.adding(days: -6), slot: .lunch)  // not in a week ending on `end`
        try db.quickAdd(kcal: 400, date: day.adding(days: -4), slot: .lunch)
        try db.quickAdd(kcal: 300, date: day, slot: .breakfast)
        try db.quickAdd(kcal: 200, date: day, slot: .dinner)
        try db.addExercise(date: day, description: "Walk", kcal: 100)
        try db.quickAdd(kcal: 800, date: day.adding(days: 1), slot: .lunch)  // pre-logged
        try db.quickAdd(kcal: 999, date: day.adding(days: 3), slot: .lunch)  // after the range

        try db.setGoal(1800)
        let data = try fetch(WeekRequest(weekContaining: end, today: day))
        XCTAssertEqual(data.settings.goalKcal, 1800)
        let week = data.summary
        XCTAssertEqual(week.rows.map(\.date), (-4...2).map { day.adding(days: $0) })
        XCTAssertEqual(week.rows.map(\.totals.foodKcal), [400, 0, 0, 0, 500, 800, 0])
        XCTAssertEqual(week.rows[4].totals.exerciseKcal, 100)
        XCTAssertEqual(week.countedDays, 3)
        XCTAssertEqual(week.avgFoodKcal, 1700.0 / 3)
        XCTAssertEqual(week.avgNetKcal, 1600.0 / 3)
    }

    /// The average per counted day: a 0-kcal entry on a day that doesn't
    /// count adds nothing, and the macros match the summary's.
    func testWeekNutrientsAverageTheCountedDaysOnly() throws {
        try db.setNutrientsEnabled(true)
        let bar = try saveFood("Bar", values: Nutrients(kcal: 200, protein: 10, fat: 8, carbs: 25, sodium: 150))
        let coffee = try saveFood("Coffee", values: Nutrients(kcal: 0, protein: 0, fat: 0, carbs: 0, potassium: 50))
        try db.logFood(foodID: bar.id!, date: day.adding(days: -3), slot: .lunch, quantity: 100, unit: .base)
        try db.logFood(foodID: bar.id!, date: day, slot: .lunch, quantity: 50, unit: .base)
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)
        try db.logFood(foodID: coffee.id!, date: day.adding(days: -1), slot: .breakfast, quantity: 100, unit: .base)
        try db.logFood(foodID: bar.id!, date: day.adding(days: -7), slot: .lunch, quantity: 100, unit: .base)  // before the range

        let data = try fetch(WeekRequest(weekContaining: day, today: day))
        let week = data.summary
        XCTAssertEqual(week.countedDays, 2)
        let nutrients = try XCTUnwrap(data.nutrients)
        func total(_ title: String) throws -> Double {
            try XCTUnwrap(nutrients.rows.first { $0.title == title }, title).total
        }
        // Summed in a different order from the summary, and a drink's values
        // aren't whole, so these compare with an accuracy.
        XCTAssertEqual(nutrients.kcal, try XCTUnwrap(week.avgFoodKcal), accuracy: 1e-9)
        XCTAssertEqual(try total("Fat"), try XCTUnwrap(week.avgFat), accuracy: 1e-9)
        XCTAssertEqual(try total("Carbohydrate"), try XCTUnwrap(week.avgCarbs), accuracy: 1e-9)
        XCTAssertEqual(try total("Protein"), try XCTUnwrap(week.avgProtein), accuracy: 1e-9)
        XCTAssertEqual(try total("Sodium"), (150 + 75) / 2, accuracy: 1e-9)
        XCTAssertEqual(try total("Potassium"), 0)
    }

    func testWeekNutrientsAreNilWithNoCountedDays() throws {
        XCTAssertNil(try fetch(WeekRequest(weekContaining: day, today: day)).nutrients)
        let coffee = try saveFood("Coffee", values: Nutrients(kcal: 0, protein: 0, fat: 0, carbs: 0, potassium: 50))
        try db.logFood(foodID: coffee.id!, date: day, slot: .breakfast, quantity: 100, unit: .base)
        let data = try fetch(WeekRequest(weekContaining: day, today: day))
        XCTAssertEqual(data.summary.countedDays, 0)
        XCTAssertNil(data.nutrients)
    }

    /// With a Monday start, a Wednesday gives Monday to Sunday.
    func testWeekRequestFollowsTheWeekStartSetting() throws {
        try db.setWeekStart(.monday)
        try db.quickAdd(kcal: 500, date: LocalDate(year: 2026, month: 12, day: 6), slot: .lunch)  // the Sunday before
        try db.quickAdd(kcal: 600, date: LocalDate(year: 2026, month: 12, day: 7), slot: .lunch)
        try db.quickAdd(kcal: 700, date: LocalDate(year: 2026, month: 12, day: 13), slot: .lunch)
        try db.quickAdd(kcal: 900, date: LocalDate(year: 2026, month: 12, day: 14), slot: .lunch)  // the Monday after

        let data = try fetch(WeekRequest(weekContaining: LocalDate(year: 2026, month: 12, day: 9), today: day))
        XCTAssertEqual(data.settings.weekStart, .monday)
        let week = data.summary
        XCTAssertEqual(week.rows.map(\.date), (7...13).map { LocalDate(year: 2026, month: 12, day: $0) })
        XCTAssertEqual(week.rows.map(\.totals.foodKcal), [600, 0, 0, 0, 0, 0, 700])
        XCTAssertEqual(week.countedDays, 2)
    }

    // MARK: Exercise off

    /// With exercise off, the day neither lists nor counts it, but the entry
    /// is kept.
    func testDayRequestLeavesOutExerciseWhenOff() throws {
        try db.setGoal(2000)
        try db.quickAdd(kcal: 1500, date: day, slot: .lunch)
        try db.addExercise(date: day, description: "Run", kcal: 300)
        try db.setExerciseMode(.off)

        let data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.exercise, [])
        XCTAssertEqual(data.totals.exerciseKcal, 0)
        XCTAssertEqual(data.remaining, 500)
        XCTAssertEqual(try db.reader.read { try ExerciseEntry.fetchCount($0) }, 1)

        try db.setExerciseMode(.addsToBudget)
        let restored = try fetch(DayRequest(date: day))
        XCTAssertEqual(restored.exercise.count, 1)
        XCTAssertEqual(restored.remaining, 800)
    }

    // MARK: Overlapping workouts

    func testAnOverlappingPairCountsOnceOnDayAndWeek() throws {
        try db.setGoal(2000)
        try db.quickAdd(kcal: 1500, date: day, slot: .lunch)
        try db.addExercise(date: day, description: "Walk", kcal: 100)
        try db.setHealthSync(since: HealthFixtures.start.addingTimeInterval(-86_400))
        try db.applyWorkouts(
            [HealthFixtures.workout(), HealthFixtures.garmin()], deleted: [], newAnchor: nil,
            expected: XCTUnwrap(db.healthSyncState()))
        let garmin = try XCTUnwrap(db.healthEntries().first)

        func check(_ kcal: Double, _ uncounted: [String], line: UInt = #line) throws {
            let data = try fetch(DayRequest(date: day))
            XCTAssertEqual(data.totals.exerciseKcal, kcal, line: line)
            XCTAssertEqual(data.remaining, 500 + kcal, line: line)
            XCTAssertEqual(Array(data.uncountedWorkouts.values), uncounted, line: line)
            let week = try fetch(WeekRequest(weekContaining: day, today: day)).summary
            XCTAssertEqual(week.rows.last?.totals.exerciseKcal, kcal, line: line)
            XCTAssertEqual(week.avgNetKcal, 1500 - kcal, line: line)
        }
        try check(310, ["Fitness"])
        try db.countWorkout(id: garmin.id!)
        try check(360, ["Garmin Connect"])
        try db.deleteExercise(id: garmin.id!)
        try check(310, [])
    }

    func testADayListsItsDeletedWorkoutsOnlyWhileHealthIsOn() throws {
        let since = HealthFixtures.start.addingTimeInterval(-86_400)
        try db.setHealthSync(since: since)
        try db.applyWorkouts(
            [HealthFixtures.garmin()], deleted: [], newAnchor: nil, expected: XCTUnwrap(db.healthSyncState()))
        XCTAssertEqual(try fetch(DayRequest(date: day)).deletedWorkouts, [])
        try db.deleteExercise(id: XCTUnwrap(db.healthEntries().first?.id))
        XCTAssertEqual(try fetch(DayRequest(date: day)).deletedWorkouts.map(\.sourceName), ["Garmin Connect"])
        XCTAssertEqual(try fetch(DayRequest(date: day.adding(days: 1))).deletedWorkouts, [])

        try db.setExerciseMode(.off)
        XCTAssertEqual(try fetch(DayRequest(date: day)).deletedWorkouts, [])
        try db.setExerciseMode(.addsToBudget)
        try db.setHealthSync(since: nil)
        XCTAssertEqual(try fetch(DayRequest(date: day)).deletedWorkouts, [])
    }

    // MARK: Exercise limits

    func testDayRequestAppliesExerciseLimits() throws {
        try db.setGoal(1500)
        let run = try db.addExercise(date: day, description: "Run", kcal: 600)

        var data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.remaining, 2100)
        XCTAssertEqual(data.summaryExercise, 600, "no limits")

        try db.setExercisePercent(50)
        try db.setExerciseMaxKcal(300)
        data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.remaining, 1800)
        XCTAssertEqual(data.countedExercise, 300)
        XCTAssertEqual(data.summaryExercise, 300, "the maximum")
        XCTAssertEqual(data.totals.exerciseKcal, 600, "everything logged")

        try db.updateExercise(run, description: "Run", kcal: 400)
        data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.remaining, 1700)
        XCTAssertEqual(data.summaryExercise, 200, "the percentage")

        try db.setExerciseMode(.trackedOnly)
        data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.remaining, 1500)
        XCTAssertEqual(data.summaryExercise, 400, "tracked only shows everything logged")

        try db.setExerciseMode(.addsToBudget)
        try db.setGoal(nil)
        XCTAssertEqual(try fetch(DayRequest(date: day)).summaryExercise, 400, "no goal")
    }

    func testDayRequestMaximumWithoutPercentage() throws {
        try db.setGoal(1500)
        try db.setExerciseMaxKcal(300)
        let run = try db.addExercise(date: day, description: "Run", kcal: 600)

        var data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.remaining, 1800)
        XCTAssertEqual(data.summaryExercise, 300)

        try db.updateExercise(run, description: "Run", kcal: 200)
        data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.remaining, 1700)
        XCTAssertEqual(data.summaryExercise, 200, "below the maximum")
    }

    func testBudgetProgressIsFoodAsAPartOfTheGoal() throws {
        try db.quickAdd(kcal: 600, date: day, slot: .lunch)
        XCTAssertNil(try fetch(DayRequest(date: day)).budgetProgress, "no goal")

        try db.setGoal(1500)
        XCTAssertEqual(try XCTUnwrap(fetch(DayRequest(date: day)).budgetProgress), 0.4, accuracy: 1e-9)

        try db.quickAdd(kcal: 1650, date: day, slot: .dinner)
        XCTAssertEqual(
            try XCTUnwrap(fetch(DayRequest(date: day)).budgetProgress), 1.5, accuracy: 1e-9, "over the goal")
    }

    func testBudgetProgressIsZeroWithNoFood() throws {
        try db.setGoal(1500)
        XCTAssertEqual(try fetch(DayRequest(date: day)).budgetProgress, 0)
    }

    func testBudgetProgressCountsOnlyExerciseAddedToTheBudget() throws {
        try db.setGoal(1500)
        try db.quickAdd(kcal: 900, date: day, slot: .lunch)
        try db.addExercise(date: day, description: "Run", kcal: 750)
        XCTAssertEqual(try XCTUnwrap(fetch(DayRequest(date: day)).budgetProgress), 0.4, accuracy: 1e-9, "of 2,250")

        try db.setExerciseMaxKcal(300)
        XCTAssertEqual(try XCTUnwrap(fetch(DayRequest(date: day)).budgetProgress), 0.5, accuracy: 1e-9, "of 1,800")

        try db.setExerciseMode(.trackedOnly)
        XCTAssertEqual(try XCTUnwrap(fetch(DayRequest(date: day)).budgetProgress), 0.6, accuracy: 1e-9, "of 1,500")
    }

    // MARK: Goal history

    /// Past days keep their split, and the targets come from the goal of the
    /// day, without its exercise.
    func testDayRequestMacroTargets() throws {
        XCTAssertNil(try fetch(DayRequest(date: day)).macroTargets)
        try db.setMacroGoals(MacroGoals(protein: 30, fat: 30, carbs: 40), today: day)
        XCTAssertNil(try fetch(DayRequest(date: day)).macroTargets, "no calorie goal")
        try db.setGoal(2000, today: day)
        try db.addExercise(date: day, description: "Run", kcal: 400)
        try db.setGoal(1800, today: day.adding(days: 2))
        try db.setMacroGoals(MacroGoals(protein: 40, fat: 20, carbs: 40), today: day.adding(days: 2))

        XCTAssertEqual(try XCTUnwrap(fetch(DayRequest(date: day)).macroTargets).protein, 150, accuracy: 1e-9)
        XCTAssertEqual(
            try XCTUnwrap(fetch(DayRequest(date: day.adding(days: 1))).macroTargets).protein, 150, accuracy: 1e-9)
        let later = try XCTUnwrap(fetch(DayRequest(date: day.adding(days: 2))).macroTargets)
        XCTAssertEqual(later.protein, 180, accuracy: 1e-9)
        XCTAssertEqual(later.fat, 40, accuracy: 1e-9)
    }

    /// An ingredient's unknown value adds 0 to the recipe's total.
    func testARecipeWithAnUnknownIngredientKeepsTheKnownValues() throws {
        let known = try saveFood("Lentils", values: Nutrients(kcal: 100, protein: 9, fat: 0, carbs: 20, folate: 180))
        let unknown = try saveFood("Sauce")
        let recipe = try db.createRecipe(name: "Stew")
        try db.addMealItem(mealID: recipe.id!, foodID: known.id!, quantity: 100, unit: .base)
        try db.addMealItem(mealID: recipe.id!, foodID: unknown.id!, quantity: 100, unit: .base)
        let foodID = try XCTUnwrap(db.reader.read {
            try Int64.fetchOne($0, sql: "SELECT id FROM food WHERE name = 'Stew'")
        })
        try db.logFood(foodID: foodID, date: day, slot: .lunch, quantity: 1, unit: .serving)
        let entries = try fetch(DayRequest(date: day)).entries(in: .lunch)
        let folate = try XCTUnwrap(NutrientTotals.compute(entries: entries).rows.first { $0.field == .folate })
        XCTAssertEqual(folate.total, 180, accuracy: 1e-9)
    }

    /// A new goal applies from its date: earlier days keep the old one.
    func testDayRequestUsesTheGoalForItsDate() throws {
        let d1 = day
        let d2 = day.adding(days: 4)
        try db.setGoal(2200, today: d1)
        try db.setGoal(1900, today: d2)
        try db.quickAdd(kcal: 1500, date: d1, slot: .lunch)

        let first = try fetch(DayRequest(date: d1))
        XCTAssertEqual(first.goal, 2200)
        XCTAssertEqual(first.remaining, 700)
        XCTAssertEqual(first.settings.goalKcal, 1900, "settings hold the current goal")
        XCTAssertEqual(try fetch(DayRequest(date: d1.adding(days: -10))).goal, 2200, "before the first change")
        XCTAssertEqual(try fetch(DayRequest(date: d2.adding(days: -1))).goal, 2200)
        XCTAssertEqual(try fetch(DayRequest(date: d2)).goal, 1900)
        XCTAssertEqual(try fetch(DayRequest(date: d2.adding(days: 5))).goal, 1900, "a day logged ahead")
    }

    /// Set then cleared on the same date leaves one NULL change, so earlier
    /// days have no goal, and their summary shows all the exercise.
    func testExerciseIsNotLimitedBeforeAClearedFirstGoal() throws {
        let d = day.adding(days: 2)
        try db.setGoal(1500, today: d)
        try db.setGoal(nil, today: d)
        try db.setExerciseMaxKcal(300)
        try db.addExercise(date: day, description: "Run", kcal: 600)

        let data = try fetch(DayRequest(date: day))
        XCTAssertNil(data.goal)
        XCTAssertNil(data.remaining)
        XCTAssertEqual(data.summaryExercise, 600)
    }

    /// A past day from when the goal was cleared has no goal while a goal is
    /// set now: the state where the Day screen shows no "Set a daily goal"
    /// prompt.
    func testADayInAClearedStretchHasNoGoalWhileOneIsSetNow() throws {
        try db.setGoal(2000, today: day)
        try db.setGoal(nil, today: day.adding(days: 2))
        try db.setGoal(1800, today: day.adding(days: 5))

        let data = try fetch(DayRequest(date: day.adding(days: 3)))
        XCTAssertNil(data.goal)
        XCTAssertEqual(data.settings.goalKcal, 1800)
    }

    func testWeekRequestGivesEachDayItsOwnGoal() throws {
        try db.setGoal(2200, today: day.adding(days: -10))
        try db.setGoal(1900, today: day.adding(days: -2))
        let week = try fetch(WeekRequest(weekContaining: day, today: day)).summary
        XCTAssertEqual(week.rows.map(\.date), (-6...0).map { day.adding(days: $0) })
        XCTAssertEqual(week.rows.map(\.goal), [2200, 2200, 2200, 2200, 1900, 1900, 1900])
    }

    /// No limits and a total that `× 100 / 100` would round down: all of it counts.
    func testDayRequestCountsAllDecimalExerciseWithoutLimits() throws {
        try db.setGoal(1500)
        try db.addExercise(date: day, description: "Walk", kcal: 0.1)
        try db.addExercise(date: day, description: "Walk", kcal: 1.3)
        let data = try fetch(DayRequest(date: day))
        XCTAssertEqual(data.summaryExercise, data.totals.exerciseKcal)
    }

    func testWeekRequestLeavesOutExerciseWhenOff() throws {
        try db.quickAdd(kcal: 2000, date: day, slot: .lunch)
        try db.addExercise(date: day, description: "Run", kcal: 300)
        try db.addExercise(date: day.adding(days: -1), description: "Walk", kcal: 100)  // an exercise-only day
        try db.setExerciseMode(.off)

        let week = try fetch(WeekRequest(weekContaining: day, today: day)).summary
        XCTAssertEqual(week.rows.map(\.totals.exerciseKcal), Array(repeating: 0, count: 7))
        XCTAssertEqual(week.avgFoodKcal, 2000)
        XCTAssertEqual(week.avgNetKcal, 2000)
        XCTAssertEqual(try db.reader.read { try ExerciseEntry.fetchCount($0) }, 2)
    }

    // MARK: SavedFoodSearchRequest

    func testRecentUseBeatsOlderFrequentUse() throws {
        let bar = try saveFood("Oat bar")
        let milk = try saveFood("Oat milk")
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let yesterday = now.timeIntervalSince1970 - 86_400
        let threeMonthsAgo = now.timeIntervalSince1970 - 90 * 86_400
        for _ in 0..<2 {
            let entry = try db.logFood(foodID: milk.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
            try setCreatedAt(entry.id!, threeMonthsAgo)
        }
        let entry = try db.logFood(foodID: bar.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
        try setCreatedAt(entry.id!, yesterday)

        let result = try fetch(SavedFoodSearchRequest(query: "oat", timeZone: utc))
        XCTAssertEqual(result.foods.map(\.food.name), ["Oat bar", "Oat milk"])
        XCTAssertEqual(result.foods.map(\.useCount), [1, 2])
        XCTAssertEqual(result.foods.first?.lastUsed, LocalDate.today(calendar: .gregorian(timeZone: utc), now: Date(timeIntervalSince1970: yesterday)))
    }

    func testSavedByCNFIDIncludesFoodsThatDontMatch() throws {
        let egg = try saveFood("Egg", cnfID: 123)
        try saveFood("Oat bar")
        let result = try fetch(SavedFoodSearchRequest(query: "oat"))
        XCTAssertEqual(result.foods.map(\.food.name), ["Oat bar"])
        XCTAssertEqual(result.savedByCNFID[123]?.food.id, egg.id)
    }

    func testWordsMatchInAnyOrder() throws {
        try saveFood("Yogurt, Greek")
        try saveFood("Yogurt, plain")
        let result = try fetch(SavedFoodSearchRequest(query: "greek yogurt"))
        XCTAssertEqual(result.foods.map(\.food.name), ["Yogurt, Greek"])
    }

    func testEmptyQueryGivesRecentListWithoutQuickAdds() throws {
        var foods: [Food] = []
        for index in 0..<22 {
            let food = try saveFood("Food \(index)")
            foods.append(food)
            let entry = try db.logFood(foodID: food.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
            try setCreatedAt(entry.id!, Double(1000 + index))
        }
        // Food 0 again, newest of all, and a quick add that must not appear.
        let again = try db.logFood(foodID: foods[0].id!, date: day, slot: .dinner, quantity: 100, unit: .base)
        try setCreatedAt(again.id!, 5000)
        let quick = try db.quickAdd(kcal: 100, date: day, slot: .dinner)
        try setCreatedAt(quick.id!, 6000)
        try saveFood("Never logged")

        let names = try fetch(SavedFoodSearchRequest(query: "")).foods.map(\.food.name)
        XCTAssertEqual(names.count, 20)
        XCTAssertEqual(Set(names).count, 20)
        XCTAssertEqual(Array(names.prefix(3)), ["Food 0", "Food 21", "Food 20"])
        XCTAssertFalse(names.contains("Never logged"))
        XCTAssertFalse(names.contains("Quick add"))
    }

    func testRecentForOneMealListsOnlyFoodsLoggedInIt() throws {
        let oats = try saveFood("Oats")
        let rice = try saveFood("Rice")
        let apple = try saveFood("Apple")
        for (food, slot, createdAt) in [(oats, Slot.breakfast, 100.0), (rice, .dinner, 200), (apple, .breakfast, 300), (oats, .lunch, 400)] {
            let entry = try db.logFood(foodID: food.id!, date: day, slot: slot, quantity: 100, unit: .base)
            try setCreatedAt(entry.id!, createdAt)
        }
        let quick = try db.quickAdd(kcal: 100, date: day, slot: .breakfast)
        try setCreatedAt(quick.id!, 500)

        // Ordered by the newest breakfast entry: Oats' lunch entry doesn't count.
        XCTAssertEqual(try fetch(SavedFoodSearchRequest(query: "", slot: .breakfast)).foods.map(\.food.name), ["Apple", "Oats"])
        XCTAssertEqual(try fetch(SavedFoodSearchRequest(query: "", slot: .snacks)).foods, [])
        XCTAssertEqual(try fetch(SavedFoodSearchRequest(query: "")).foods.map(\.food.name), ["Oats", "Apple", "Rice"])
        // A search ignores the meal.
        XCTAssertEqual(try fetch(SavedFoodSearchRequest(query: "rice", slot: .breakfast)).foods.map(\.food.name), ["Rice"])
    }

    // MARK: Other requests

    func testSettingsRequestDefaults() throws {
        XCTAssertEqual(try fetch(SettingsRequest()), AppSettings(goalKcal: nil, exerciseMode: .addsToBudget))
        XCTAssertFalse(try fetch(SettingsRequest()).alcoholEnabled)
    }

    // MARK: Weight

    /// Applies one sync from Apple Health.
    private func sync(_ kind: WeightKind, _ readings: [HealthReading], deleted: [UUID] = []) throws {
        try db.applyWeightChanges(
            readings, kind: kind, deleted: deleted, newAnchor: nil,
            expected: XCTUnwrap(db.weightSyncState(for: kind)))
    }

    func testTheWeightTabStartsEmpty() throws {
        XCTAssertEqual(try fetch(WeightRequest()), .empty)
        XCTAssertEqual(try fetch(DeletedReadingsRequest()), [])
    }

    func testHiddenBodyFatLeavesOutLinesWithOnlyBodyFat() throws {
        try db.setWeightEnabled(true)
        try db.setWeightHealth(true)
        try sync(.weight, [HealthFixtures.reading(value: 82.4)])
        try sync(.bodyFat, [
            HealthFixtures.reading(kind: .bodyFat, value: 21.3),
            HealthFixtures.reading(kind: .bodyFat, value: 22, offset: 60),
        ])

        var data = try fetch(WeightRequest())
        XCTAssertFalse(data.settings.bodyFatEnabled)
        XCTAssertEqual(data.weighIns.map { $0.weight?.value }, [82.4])
        XCTAssertEqual(data.weighIns.first?.bodyFat?.value, 21.3, "kept, so that deleting removes both")

        // WG9: it is there once body fat is shown.
        try db.setBodyFatEnabled(true)
        data = try fetch(WeightRequest())
        XCTAssertEqual(data.weighIns.map { $0.bodyFat?.value }, [22, 21.3])
        XCTAssertEqual(data.summary.weight.latest?.value, 82.4)
        XCTAssertEqual(data.summary.bodyFat.latest?.value, 22)
    }

    /// After flying west, a later reading can be on an earlier day.
    func testWeighInsAreSortedByDayThenTime() throws {
        let start = HealthFixtures.start, now = start.addingTimeInterval(86_400)
        let east = try XCTUnwrap(TimeZone(secondsFromGMT: 9 * 3600))
        try db.addWeighIn(weight: 80, bodyFat: nil, takenAt: start, now: now, timeZone: east)
        try db.addWeighIn(weight: 81, bodyFat: nil, takenAt: start.addingTimeInterval(3600), now: now, timeZone: utc)
        try db.addWeighIn(weight: 82, bodyFat: nil, takenAt: start.addingTimeInterval(1800), now: now, timeZone: utc)
        let data = try fetch(WeightRequest())
        XCTAssertEqual(data.weighIns.map { $0.weight?.value }, [80, 81, 82])
        XCTAssertEqual(data.weighIns.map(\.date), [day.adding(days: 1), day, day])
        XCTAssertEqual(data.summary.weight.latest?.value, 80)
    }

    func testTheSummaryUsesTheStartingDate() throws {
        let start = HealthFixtures.start
        try db.addWeighIn(weight: 82, bodyFat: nil, takenAt: start, now: start, timeZone: utc)
        let later = start.addingTimeInterval(3 * 86_400)
        try db.addWeighIn(weight: 81, bodyFat: nil, takenAt: later, now: later, timeZone: utc)
        XCTAssertNil(try fetch(WeightRequest()).summary.weight.change)
        try db.setWeightStart(day)
        XCTAssertEqual(try fetch(WeightRequest()).summary.weight.change, -1)
    }

    func testExerciseUsesTheWeightClosestToItsDay() throws {
        let start = HealthFixtures.start, later = start.addingTimeInterval(10 * 86_400)
        try db.setWeightEnabled(true)
        XCTAssertNil(try fetch(ExerciseWeightRequest(date: day)), "no reading")
        try db.addWeighIn(weight: 82, bodyFat: 20, takenAt: start, now: start, timeZone: utc)
        try db.addWeighIn(weight: 78, bodyFat: 19, takenAt: later, now: later, timeZone: utc)
        XCTAssertEqual(try fetch(ExerciseWeightRequest(date: day.adding(days: -5)))?.value, 82)
        XCTAssertEqual(try fetch(ExerciseWeightRequest(date: day.adding(days: 2)))?.value, 82)
        XCTAssertEqual(try fetch(ExerciseWeightRequest(date: day.adding(days: 9)))?.value, 78)
        XCTAssertEqual(try fetch(ExerciseWeightRequest(date: day.adding(days: 30)))?.value, 78)

        try db.setWeightEnabled(false)
        XCTAssertNil(try fetch(ExerciseWeightRequest(date: day)), "weight isn't tracked")
    }

    func testDeletedReadingsAreOfferedWhileTheyCanBeRestored() throws {
        try db.setWeightEnabled(true)
        try db.setWeightHealth(true)
        let weight = HealthFixtures.reading(), bodyFat = HealthFixtures.reading(kind: .bodyFat, value: 20, offset: 60)
        try sync(.weight, [weight])
        try sync(.bodyFat, [bodyFat])
        XCTAssertFalse(try fetch(WeightRequest()).hasDeleted)
        for weighIn in try db.weighIns() {
            try db.deleteWeighIn(weighIn)
        }

        // Body fat is hidden, so its line is left out.
        XCTAssertTrue(try fetch(WeightRequest()).hasDeleted)
        XCTAssertEqual(try fetch(DeletedReadingsRequest()).map(\.id.weight), [weight.id.uuidString])
        try db.setWeightHealth(false)
        XCTAssertFalse(try fetch(WeightRequest()).hasDeleted, "Apple Health is off")
        try db.setWeightHealth(true)

        // Deleted in Health too: only the hidden body fat is left.
        try sync(.weight, [], deleted: [weight.id])
        XCTAssertFalse(try fetch(WeightRequest()).hasDeleted)
        XCTAssertEqual(try fetch(DeletedReadingsRequest()), [])
        try db.setBodyFatEnabled(true)
        XCTAssertTrue(try fetch(WeightRequest()).hasDeleted)
        XCTAssertEqual(try fetch(DeletedReadingsRequest()).map(\.id.bodyFat), [bodyFat.id.uuidString])
    }

    /// WG1: nothing changes until Weight is turned on.
    func testTheWeightTabIsBetweenFoodsAndSettings() {
        XCTAssertEqual(
            RootTabs.tabs(weightEnabled: AppSettings.defaults.weightEnabled), [.day, .week, .foods, .settings])
        XCTAssertEqual(RootTabs.tabs(weightEnabled: true), [.day, .week, .foods, .weight, .settings])
    }

    /// Each sentence shows only when its condition holds.
    func testTheWeightFooterFollowsTheSwitches() {
        func starts(_ settings: AppSettings, isAvailable: Bool = true, needsAccess: Bool = false) -> [String] {
            WeightSettingsView.weightFooter(settings, isAvailable: isAvailable, needsAccess: needsAccess)
                .map { $0.split(separator: " ").prefix(3).joined(separator: " ") }
        }
        var settings = AppSettings.defaults
        XCTAssertEqual(starts(settings), ["Adds a Weight"])
        settings.weightEnabled = true
        XCTAssertEqual(starts(settings, isAvailable: false), ["Adds a Weight"])
        XCTAssertEqual(starts(settings), ["Adds a Weight", "Apple Health adds"])
        let hint = "Turn on Show body fat to see body fat."
        XCTAssertTrue(WeightSettingsView.weightFooter(settings, isAvailable: true, needsAccess: false).last!.hasSuffix(hint))
        settings.bodyFatEnabled = true
        XCTAssertFalse(WeightSettingsView.weightFooter(settings, isAvailable: true, needsAccess: false).last!.hasSuffix(hint))
        settings.weightHealth = true
        XCTAssertEqual(starts(settings), ["Adds a Weight"])
        XCTAssertEqual(
            starts(settings, needsAccess: true),
            ["Adds a Weight", "Tap Allow access"])
        XCTAssertEqual(starts(settings, isAvailable: false), ["Adds a Weight"])
    }

    func testWeightSettings() throws {
        var settings = try fetch(SettingsRequest())
        XCTAssertFalse(settings.weightEnabled)
        XCTAssertFalse(settings.bodyFatEnabled)
        XCTAssertFalse(settings.weightHealth)
        XCTAssertNil(settings.weightStart)

        try db.setWeightEnabled(true)
        try db.setBodyFatEnabled(true)
        try db.setWeightHealth(true)
        try db.setWeightStart(LocalDate(year: 2026, month: 3, day: 10))
        settings = try fetch(SettingsRequest())
        XCTAssertTrue(settings.weightEnabled)
        XCTAssertTrue(settings.bodyFatEnabled)
        XCTAssertTrue(settings.weightHealth)
        XCTAssertEqual(settings.weightStart, LocalDate(year: 2026, month: 3, day: 10))

        // Unreadable values read as the defaults.
        try db.writer.write {
            try $0.execute(sql: """
                UPDATE setting SET value = 'yes' WHERE key IN ('weight_enabled', 'body_fat_enabled', 'weight_health');
                UPDATE setting SET value = '2026-02-30' WHERE key = 'weight_start';
                """)
        }
        XCTAssertEqual(try fetch(SettingsRequest()), .defaults)

        try db.setWeightStart(LocalDate(year: 2026, month: 3, day: 10))
        try db.setWeightStart(nil)
        XCTAssertNil(try fetch(SettingsRequest()).weightStart)
    }

    func testGoalWeightSettings() throws {
        let today = LocalDate(year: 2026, month: 12, day: 21)
        XCTAssertEqual(try fetch(SettingsRequest()).weightPace, .half, "the default")

        try db.setGoalWeight(75.5)
        try db.setWeightPace(.quarter)
        try db.setSex(.female)
        try db.setBirthYear(1986, today: today)
        try db.setHeight(165.5)
        try db.setActivityLevel(.veryActive)
        try db.setSuggestWithBodyFat(true)
        var expected = AppSettings.defaults
        expected.goalWeight = 75.5
        expected.weightPace = .quarter
        expected.sex = .female
        expected.birthYear = 1986
        expected.heightCm = 165.5
        expected.activityLevel = .veryActive
        expected.suggestWithBodyFat = true
        XCTAssertEqual(try fetch(SettingsRequest()), expected)
        try db.setWeightPace(.maintain)
        expected.weightPace = .maintain
        XCTAssertEqual(try fetch(SettingsRequest()), expected)

        // Out of range: refused, and the old values stay.
        func refuses(_ error: AppDatabaseError, _ body: () throws -> Void) {
            XCTAssertThrowsError(try body()) { XCTAssertEqual($0 as? AppDatabaseError, error) }
        }
        for kg in [19.9, 350.1, .nan] { refuses(.weightOutOfRange) { try db.setGoalWeight(kg) } }
        for cm in [99.9, 250.1, .nan] { refuses(.heightOutOfRange) { try db.setHeight(cm) } }
        for year in [1899, 2027] { refuses(.birthYearOutOfRange) { try db.setBirthYear(year, today: today) } }
        XCTAssertEqual(try fetch(SettingsRequest()), expected)

        // The limits themselves are accepted.
        for kg in [20.0, 350] { XCTAssertNoThrow(try db.setGoalWeight(kg)) }
        for cm in [100.0, 250] { XCTAssertNoThrow(try db.setHeight(cm)) }
        for year in [1900, 2026] { XCTAssertNoThrow(try db.setBirthYear(year, today: today)) }

        // Unreadable values read as unset.
        try db.writer.write {
            try $0.execute(sql: """
                UPDATE setting SET value = 'x' WHERE key IN ('goal_weight', 'weight_pace', 'sex', 'birth_year',
                    'height_cm', 'activity_level', 'suggest_with_body_fat')
                """)
            XCTAssertEqual($0.changesCount, 7)
        }
        XCTAssertEqual(try fetch(SettingsRequest()), .defaults)

        // Nil clears.
        try db.setGoalWeight(nil)
        try db.setSex(nil)
        try db.setBirthYear(nil)
        try db.setHeight(nil)
        try db.setActivityLevel(nil)
        let left = try db.reader.read { try String.fetchAll($0, sql: "SELECT key FROM setting ORDER BY key") }
        XCTAssertEqual(left, ["suggest_with_body_fat", "weight_pace"])
    }

    func testSlotPreviewReturnsEntriesAndTotal() throws {
        let food = try saveFood("Rice")
        try db.logFood(foodID: food.id!, date: day, slot: .dinner, quantity: 150, unit: .base)
        try db.quickAdd(kcal: 80, date: day, slot: .dinner)
        try db.quickAdd(kcal: 999, date: day, slot: .lunch)
        let wine = try db.addDrink(
            date: day, type: .wine, subtype: "red", abv: 12, volume: 142, count: 1, slot: .dinner)
        try db.addDrink(date: day, type: .beer, subtype: "regular", abv: 5, volume: 341, count: 1)

        let preview = try fetch(SlotPreviewRequest(date: day, slot: .dinner))
        XCTAssertEqual(preview.entries.map(\.name), ["Rice", "Quick add"])
        XCTAssertEqual(preview.drinks.map(\.id), [wine.id])
        XCTAssertEqual(preview.totalKcal, 230 + wine.kcal, accuracy: 1e-9)

        // A slot with only a drink previews it, so it can be copied.
        let cooler = try db.addDrink(
            date: day, type: .cider, subtype: "cooler", abv: 5, volume: 341, count: 1, slot: .snacks)
        let drinksOnly = try fetch(SlotPreviewRequest(date: day, slot: .snacks))
        XCTAssertTrue(drinksOnly.entries.isEmpty)
        XCTAssertEqual(drinksOnly.drinks.map(\.id), [cooler.id])
        XCTAssertEqual(drinksOnly.totalKcal, cooler.kcal, accuracy: 1e-9)
    }

    func testSlotPreviewExcludingLeavesOutItems() throws {
        let entry = try db.quickAdd(kcal: 80, date: day, slot: .dinner)
        let other = try db.quickAdd(kcal: 100, date: day, slot: .dinner)
        let wine = try db.addDrink(
            date: day, type: .wine, subtype: "red", abv: 12, volume: 142, count: 1, slot: .dinner)
        XCTAssertEqual(entry.id, wine.id, "The same id, in separate tables")

        let preview = try fetch(SlotPreviewRequest(date: day, slot: .dinner))
        XCTAssertEqual(preview.itemIDs, [.entry(entry.id!), .entry(other.id!), .drink(wine.id!)])

        let withoutEntry = preview.excluding([.entry(entry.id!)])
        XCTAssertEqual(withoutEntry.itemIDs, [.entry(other.id!), .drink(wine.id!)])
        XCTAssertEqual(withoutEntry.totalKcal, 100 + wine.kcal, accuracy: 1e-9)

        let withoutDrink = preview.excluding([.drink(wine.id!)])
        XCTAssertEqual(withoutDrink.itemIDs, [.entry(entry.id!), .entry(other.id!)])
        XCTAssertEqual(withoutDrink.totalKcal, 180, accuracy: 1e-9)

        XCTAssertEqual(preview.excluding([.entry(999), .drink(999)]), preview)
        XCTAssertEqual(preview.excluding(preview.itemIDs), .empty)
    }

    func testFoodDetailReturnsPortionsInOrder() throws {
        let food = try saveFood("Apple", portions: [
            PortionValue(label: "1 medium", amount: 182),
            PortionValue(label: "1 cup", amount: 125),
            PortionValue(label: "1 large", amount: 223),
        ])
        let detail = try XCTUnwrap(try fetch(FoodDetailRequest(foodID: food.id!)))
        XCTAssertEqual(detail.food.name, "Apple")
        XCTAssertEqual(detail.portions.map(\.label), ["1 medium", "1 cup", "1 large"])

        try db.deleteFood(id: food.id!)
        XCTAssertNil(try fetch(FoodDetailRequest(foodID: food.id!)))
    }

    // MARK: SavedFoodsListRequest

    func testSavedFoodsListFiltersAndSortsByName() throws {
        try saveFood("Yogurt, plain")
        try saveFood("apple")
        try saveFood("Yogurt, Greek")
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "", scope: .all)).map(\.food.name), ["apple", "Yogurt, Greek", "Yogurt, plain"])
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "greek yogurt", scope: .all)).map(\.food.name), ["Yogurt, Greek"])
    }

    func testSavedFoodsListCountsUses() throws {
        let rice = try saveFood("Rice")
        try db.logFood(foodID: rice.id!, date: day, slot: .dinner, quantity: 150, unit: .base)
        try db.logFood(foodID: rice.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "rice", scope: .all)).map(\.useCount), [2])
    }

    func testSavedFoodsListScopesPartitionByListed() throws {
        let muffin = try saveFood("Muffin")
        try db.setFoodListed(id: muffin.id!, listed: true)
        try saveFood("Apple", cnfID: 11)
        try saveFood("Oats", cnfID: 10)

        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "", scope: .listed)).map(\.food.name), ["Muffin"])
        XCTAssertEqual(
            try fetch(SavedFoodsListRequest(query: "", scope: .logged)).map(\.food.name), ["Apple", "Oats"],
            "never logged: by name")
        XCTAssertEqual(
            try fetch(SavedFoodsListRequest(query: "", scope: .all)).map(\.food.name), ["Apple", "Muffin", "Oats"])
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "muffin", scope: .logged)), [])
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "oats", scope: .all)).map(\.food.name), ["Oats"])

        // One search across both lists: a listed and an unlisted apple, by name.
        let appleMuffin = try saveFood("Apple muffin")
        try db.setFoodListed(id: appleMuffin.id!, listed: true)
        XCTAssertEqual(
            try fetch(SavedFoodsListRequest(query: "apple", scope: .all)).map(\.food.name), ["Apple", "Apple muffin"])
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "apple", scope: .listed)).map(\.food.name), ["Apple muffin"])
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "apple", scope: .logged)).map(\.food.name), ["Apple"])
    }

    /// Logged foods: the newest entry first, ties by newest entry id,
    /// then foods never logged, by name.
    func testLoggedFoodsSortByNewestEntry() throws {
        let rice = try saveFood("Rice", cnfID: 1)
        let beans = try saveFood("Beans", cnfID: 2)
        let corn = try saveFood("Corn", cnfID: 3)
        try saveFood("Zucchini", cnfID: 4)
        try saveFood("Kale", cnfID: 5)
        let old = try db.logFood(foodID: rice.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
        let new = try db.logFood(foodID: beans.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
        let tie = try db.logFood(foodID: corn.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
        try setCreatedAt(old.id!, 1_000)
        try setCreatedAt(new.id!, 3_000)
        try setCreatedAt(tie.id!, 3_000)

        XCTAssertEqual(
            try fetch(SavedFoodsListRequest(query: "", scope: .logged, timeZone: utc)).map(\.food.name),
            ["Corn", "Beans", "Rice", "Kale", "Zucchini"])
    }

    // MARK: OlderEntriesRequest

    /// A per-serving bar logged on three days, then edited.
    private func loggedBar() throws -> (food: Food, entries: [LogEntry]) {
        let food = try db.saveFood(barDraft(kcal: 2500), id: nil)
        var entries: [LogEntry] = []
        for offset in 0..<3 {
            let entry = try db.logFood(foodID: food.id!, date: day.adding(days: -offset), slot: .snacks, quantity: 1, unit: .serving)
            try setCreatedAt(entry.id!, Double(1000 - offset))
            entries.append(entry)
        }
        return (food, entries)
    }

    private func barDraft(kcal: Double, name: String = "Granola bar", protein: Double? = 4) -> FoodDraft {
        FoodDraft(
            name: name, brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .serving,
            servingLabel: "1 bar", per100OrServing: Nutrients(kcal: kcal, protein: protein, fat: 7, carbs: 29))
    }

    func testOlderEntriesListsChangedValuesNewestFirst() throws {
        let bar = try loggedBar()
        XCTAssertEqual(try fetch(OlderEntriesRequest(foodID: bar.food.id!))?.entries, [])

        try db.saveFood(barDraft(kcal: 250), id: bar.food.id)
        let older = try XCTUnwrap(try fetch(OlderEntriesRequest(foodID: bar.food.id!)))
        XCTAssertEqual(older.food.kcal, 250)
        XCTAssertEqual(older.entries.map(\.id), bar.entries.map(\.id))
        XCTAssertEqual(older.differentBasisCount, 0)
    }

    func testRenameAloneListsNothing() throws {
        let bar = try loggedBar()
        try db.saveFood(barDraft(kcal: 2500, name: "Oat bar"), id: bar.food.id)
        XCTAssertEqual(try fetch(OlderEntriesRequest(foodID: bar.food.id!))?.entries, [])
    }

    func testUnknownMacroCountsAsDifferent() throws {
        let bar = try loggedBar()
        try db.saveFood(barDraft(kcal: 2500, protein: nil), id: bar.food.id)
        XCTAssertEqual(try fetch(OlderEntriesRequest(foodID: bar.food.id!))?.entries.count, 3)
    }

    /// Filling in a nutrient on the food offers to update its entries.
    func testANutrientAloneCountsAsDifferent() throws {
        let bar = try loggedBar()
        var salted = barDraft(kcal: 2500)
        salted.per100OrServing.sodium = 120
        try db.saveFood(salted, id: bar.food.id)
        XCTAssertEqual(try fetch(OlderEntriesRequest(foodID: bar.food.id!))?.entries.count, 3)
    }

    // MARK: Nutrient settings

    func testNutrientSettingsRoundTripAndIgnoreUnknownCodes() throws {
        var settings = try fetch(SettingsRequest())
        XCTAssertFalse(settings.nutrientsEnabled)
        XCTAssertEqual(settings.visibleNutrients, [])

        try db.setNutrientsEnabled(true)
        try db.setNutrientHidden(.iron, hidden: true)
        try db.setNutrientHidden(.transFat, hidden: true)
        try db.setNutrientHidden(.iron, hidden: false)
        settings = try fetch(SettingsRequest())
        XCTAssertTrue(settings.nutrientsEnabled)
        XCTAssertEqual(settings.hiddenNutrients, [.transFat])
        XCTAssertEqual(settings.visibleNutrients, NutrientField.allCases.filter { $0 != .transFat })

        try db.writer.write {
            try $0.execute(sql: "UPDATE setting SET value = 'sodium,vitamin_e,' WHERE key = 'nutrients_hidden'")
        }
        XCTAssertEqual(try fetch(SettingsRequest()).hiddenNutrients, [.sodium])
    }

    func testAllNutrientsCanBeHiddenAndShownAtOnce() throws {
        try db.setNutrientsEnabled(true)
        try db.setNutrientHidden(.iron, hidden: true)

        try db.setAllNutrientsHidden(true)
        var settings = try fetch(SettingsRequest())
        XCTAssertEqual(settings.hiddenNutrients, Set(NutrientField.allCases))
        XCTAssertEqual(settings.visibleNutrients, [])

        // Then pick out a couple.
        try db.setNutrientHidden(.sodium, hidden: false)
        try db.setNutrientHidden(.fibre, hidden: false)
        settings = try fetch(SettingsRequest())
        XCTAssertEqual(settings.visibleNutrients, NutrientField.allCases.filter { [.sodium, .fibre].contains($0) })

        try db.setAllNutrientsHidden(false)
        settings = try fetch(SettingsRequest())
        XCTAssertEqual(settings.hiddenNutrients, [])
        XCTAssertEqual(settings.visibleNutrients, NutrientField.allCases)
    }

    func testDifferentBasisIsCountedNotListed() throws {
        let bar = try loggedBar()
        var per100 = barDraft(kcal: 450)
        per100.basis = .g
        per100.servingLabel = nil
        per100.portions = [PortionValue(label: "1 bar", amount: 40)]
        try db.saveFood(per100, id: bar.food.id)

        let older = try XCTUnwrap(try fetch(OlderEntriesRequest(foodID: bar.food.id!)))
        XCTAssertEqual(older.entries, [])
        XCTAssertEqual(older.differentBasisCount, 3)
    }

    func testApplyingCurrentValuesEmptiesTheList() throws {
        let bar = try loggedBar()
        try db.saveFood(barDraft(kcal: 250), id: bar.food.id)
        try db.updateEntry(id: bar.entries[1].id!, quantity: 1.5, unit: .serving)

        try db.applyCurrentFoodValues(entryID: bar.entries[0].id!)
        XCTAssertEqual(try fetch(OlderEntriesRequest(foodID: bar.food.id!))?.entries.count, 2)

        try db.applyCurrentFoodValues(entryIDs: bar.entries.dropFirst().map { $0.id! })
        XCTAssertEqual(try fetch(OlderEntriesRequest(foodID: bar.food.id!))?.entries, [])
        // CUJ 5: the 1.5-serving entry now shows 375 kcal.
        XCTAssertEqual(try db.entry(id: bar.entries[1].id!).totals.kcal, 375, accuracy: 1e-9)
    }

    func testOlderEntriesIsNilForDeletedFood() throws {
        let bar = try loggedBar()
        try db.deleteFood(id: bar.food.id!)
        XCTAssertNil(try fetch(OlderEntriesRequest(foodID: bar.food.id!)))
    }

    // MARK: Meals

    func testMealsListFiltersCountsAndTotals() throws {
        let rice = try saveFood("Rice", portions: [PortionValue(label: "1 cup", amount: 200)])
        let beans = try saveFood("Beans")
        let bowl = try db.createMeal(name: "Rice bowl")
        try db.addMealItem(mealID: bowl.id!, foodID: rice.id!, quantity: 1, unit: .portion(label: "1 cup", amount: 200))
        try db.addMealItem(mealID: bowl.id!, foodID: beans.id!, quantity: 150, unit: .base)
        try db.createMeal(name: "Another")

        let all = try fetch(MealsListRequest(query: ""))
        XCTAssertEqual(all.map(\.meal.name), ["Another", "Rice bowl"])
        XCTAssertFalse(all[0].canLog, "an empty meal can't be logged")

        let found = try fetch(MealsListRequest(query: "bowl"))
        XCTAssertEqual(found.map(\.meal.name), ["Rice bowl"])
        XCTAssertEqual(found[0].items.count, 2)
        XCTAssertEqual(found[0].totalKcal, 200 + 150, accuracy: 1e-9)
        XCTAssertFalse(found[0].isPartial)
        XCTAssertTrue(found[0].canLog)
    }

    func testMealWithUnavailableItemIsPartialAndNotLoggable() throws {
        let rice = try saveFood("Rice", portions: [PortionValue(label: "1 cup", amount: 200)])
        let beans = try saveFood("Beans")
        let bowl = try db.createMeal(name: "Bowl")
        try db.addMealItem(mealID: bowl.id!, foodID: rice.id!, quantity: 1, unit: .portion(label: "1 cup", amount: 200))
        try db.addMealItem(mealID: bowl.id!, foodID: beans.id!, quantity: 150, unit: .base)
        // The base item's food becomes per serving: factor() would trap on it.
        var draft = FoodDraft(food: beans, portions: [])
        draft.basis = .serving
        draft.servingLabel = "1 can"
        try db.saveFood(draft, id: beans.id)

        let detail = try XCTUnwrap(fetch(MealDetailRequest(mealID: bowl.id!)))
        XCTAssertEqual(detail.items.map(\.food.name), ["Rice", "Beans"])
        XCTAssertEqual(detail.items[0].unit, .portion(label: "1 cup", amount: 200))
        XCTAssertNil(detail.items[1].unit)
        XCTAssertNil(detail.items[1].totals)
        XCTAssertEqual(detail.totalKcal, 200, accuracy: 1e-9)
        XCTAssertTrue(detail.isPartial)
        XCTAssertFalse(detail.canLog)

        let listed = try fetch(MealsListRequest(query: ""))
        XCTAssertEqual(listed.first?.totalKcal ?? 0, 200, accuracy: 1e-9)
        XCTAssertEqual(listed.first?.canLog, false)
    }

    func testRecipesAreListedApartFromMealsAndFoods() throws {
        let beans = try saveFood("Beans")
        try db.createMeal(name: "Bean lunch")
        let chili = try db.createRecipe(name: "Bean chili")
        try db.addMealItem(mealID: chili.id!, foodID: beans.id!, quantity: 400, unit: .base)
        try db.setServings(mealID: chili.id!, servings: 2)

        XCTAssertEqual(try fetch(MealsListRequest(query: "")).map(\.meal.name), ["Bean lunch"])
        let recipes = try fetch(MealsListRequest(query: "bean", recipes: true))
        XCTAssertEqual(recipes.map(\.meal.name), ["Bean chili"])
        XCTAssertEqual(recipes[0].recipeFood?.kcal ?? 0, 200, accuracy: 1e-9)
        XCTAssertEqual(recipes[0].totalKcal, 400, accuracy: 1e-9)
        XCTAssertEqual(try fetch(MealsListRequest(query: "soup", recipes: true)), [])

        // The recipe's linked food is in no scope; adding the ingredient doesn't list it.
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "", scope: .all)).map(\.food.name), ["Beans"])
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "", scope: .listed)), [])
        XCTAssertEqual(try fetch(SavedFoodsListRequest(query: "", scope: .logged)).map(\.food.name), ["Beans"])
        XCTAssertEqual(try fetch(SavedFoodSearchRequest(query: "bean")).foods.map(\.food.name), ["Beans"])
    }

    func testMealWithAnEmptyRecipeIsPartialUntilItHasIngredients() throws {
        let beans = try saveFood("Beans")
        let chili = try db.createRecipe(name: "Chili")
        let item = try db.addMealItem(mealID: chili.id!, foodID: beans.id!, quantity: 400, unit: .base)
        let lunch = try db.createMeal(name: "Lunch")
        try db.addMealItem(mealID: lunch.id!, foodID: beans.id!, quantity: 100, unit: .base)
        try db.addMealItem(mealID: lunch.id!, foodID: chili.recipeFoodId!, quantity: 1, unit: .serving)
        func detail() throws -> MealDetail { try XCTUnwrap(fetch(MealDetailRequest(mealID: lunch.id!))) }
        XCTAssertTrue(try detail().canLog)
        XCTAssertEqual(try detail().totalKcal, 500, accuracy: 1e-9)

        try db.deleteMealItem(id: item.id!)
        let empty = try detail()
        XCTAssertEqual(empty.items.map(\.isEmptyRecipe), [false, true])
        XCTAssertEqual(empty.items.map(\.isAvailable), [true, false])
        XCTAssertFalse(empty.canLog)
        XCTAssertEqual(empty.totalKcal, 100, accuracy: 1e-9)

        try db.addMealItem(mealID: chili.id!, foodID: beans.id!, quantity: 200, unit: .base)
        XCTAssertTrue(try detail().canLog)
        XCTAssertEqual(try detail().totalKcal, 300, accuracy: 1e-9)
    }

    func testRecentListsARecipeWithIngredientsUnlessLeftOut() throws {
        let beans = try saveFood("Beans")
        let chili = try db.createRecipe(name: "Chili")
        let item = try db.addMealItem(mealID: chili.id!, foodID: beans.id!, quantity: 400, unit: .base)
        func recent(includesRecipes: Bool = true) throws -> [String] {
            try fetch(SavedFoodSearchRequest(query: "", includesRecipes: includesRecipes)).foods.map(\.food.name)
        }
        XCTAssertEqual(try recent(), [], "not logged yet")

        try db.logFood(foodID: beans.id!, date: day, slot: .lunch, quantity: 100, unit: .base)
        try db.logFood(foodID: chili.recipeFoodId!, date: day, slot: .lunch, quantity: 1, unit: .serving)
        XCTAssertEqual(try recent(), ["Chili", "Beans"])
        XCTAssertEqual(try recent(includesRecipes: false), ["Beans"])

        try db.deleteMealItem(id: item.id!)
        XCTAssertEqual(try recent(), ["Beans"], "no ingredients")
        XCTAssertEqual(try recent(includesRecipes: false), ["Beans"])
    }

    func testMealDetailIsNilForDeletedMeal() throws {
        let meal = try db.createMeal(name: "Gone")
        try db.deleteMeal(id: meal.id!)
        XCTAssertNil(try fetch(MealDetailRequest(mealID: meal.id!)))
    }

    // MARK: Steps

    /// A day with only steps is on Week too, with the same calories as on Day.
    /// Steps off, or exercise off, hides them on every day and keeps them.
    func testStepsOnDayAndWeek() throws {
        let db = try AppDatabase.inMemory()
        let date = LocalDate(year: 2026, month: 12, day: 8)
        try db.writer.write {
            try DaySteps(date: date, steps: 12_000, everydaySteps: 9000, kcalPerStep: 0.025).insert($0)
        }
        func day() throws -> DayData { try db.reader.read { try DayRequest(date: date).fetch($0) } }
        func week() throws -> Double? {
            try db.reader.read { try WeekRequest(weekContaining: date, today: date).fetch($0) }
                .summary.rows.first { $0.date == date }?.totals.exerciseKcal
        }
        func chart() throws -> [LocalDate: Int] {
            try db.reader.read { try WeekRequest(weekContaining: date, today: date).fetch($0) }.steps
        }
        XCTAssertNil(try day().steps)
        XCTAssertEqual(try week(), 0)
        XCTAssertEqual(try chart(), [:])

        try db.setStepsSince(date.adding(days: 1))
        XCTAssertEqual(try day().steps?.steps, 12_000, "a day before steps were turned on again")
        XCTAssertEqual(try day().totals.exerciseKcal, 100)
        XCTAssertEqual(try week(), 100)
        XCTAssertEqual(try chart(), [date: 12_000], "workouts included")
        try db.setStepBaseline(8000)
        XCTAssertEqual(try day().totals.exerciseKcal, 25)
        XCTAssertEqual(try week(), 25)

        try db.setExerciseMode(.off)
        XCTAssertNil(try day().steps)
        XCTAssertEqual(try chart(), [:])
        XCTAssertEqual(try day().totals.exerciseKcal, 0)
        XCTAssertEqual(try week(), 0)
        try db.setExerciseMode(.addsToBudget)
        XCTAssertEqual(try week(), 25)
    }
}
