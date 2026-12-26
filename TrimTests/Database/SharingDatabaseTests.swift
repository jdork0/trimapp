import GRDB
import XCTest
@testable import Trim

final class SharingDatabaseTests: XCTestCase {
    /// The sender's and the receiver's phones.
    private var sender: AppDatabase!
    private var receiver: AppDatabase!

    override func setUpWithError() throws {
        sender = try AppDatabase.inMemory()
        receiver = try AppDatabase.inMemory()
    }

    // MARK: Helpers

    private func milk(kcal: Double = 50, barcode: String? = "0012345678905", brand: String? = "Dairy") -> FoodDraft {
        FoodDraft(
            name: "Milk", brand: brand, source: .off, barcode: barcode, cnfID: nil, basis: .ml, servingLabel: nil,
            per100OrServing: Nutrients(kcal: kcal, protein: 3.4, calcium: 125),
            portions: [PortionValue(label: "1 cup", amount: 250), PortionValue(label: "1 glass", amount: 200)])
    }

    private var bar: FoodDraft {
        FoodDraft(
            name: "Bar", brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .serving, servingLabel: "1 bar",
            per100OrServing: Nutrients(kcal: 190, protein: 4, fat: 7, carbs: 29))
    }

    private let apple = FoodDraft(
        name: "Apple", brand: nil, source: .cnf, barcode: nil, cnfID: 1001, basis: .g, servingLabel: nil,
        per100OrServing: Nutrients(kcal: 52, protein: 0.3))

    /// Sends through a file, as the app does.
    private func send(_ item: SharedItem) throws {
        try receiver.add(SharedItem(data: item.data()))
    }

    private func foods(_ db: AppDatabase) throws -> [Food] {
        try db.reader.read { try Food.order(Column("id")).fetchAll($0) }
    }

    private func details(_ db: AppDatabase) throws -> [MealDetail] {
        try db.reader.read { db in try Meal.order(Column("id")).fetchAll(db).map { try MealDetail.fetch(db, meal: $0) } }
    }

    private func recipe(_ name: String = "Shake", milk: FoodDraft? = nil) throws -> Meal {
        let milkID = try sender.saveFood(milk ?? self.milk(), id: nil).id!
        let barID = try sender.saveFood(bar, id: nil).id!
        let recipe = try sender.createRecipe(name: name)
        try sender.addMealItem(mealID: recipe.id!, foodID: milkID, quantity: 1.5, unit: .portion(label: "1 cup", amount: 250))
        try sender.addMealItem(mealID: recipe.id!, foodID: barID, quantity: 1, unit: .serving)
        try sender.setServings(mealID: recipe.id!, servings: 3)
        return recipe
    }

    // MARK: Sending and adding

    func testAFoodArrivesTheSame() throws {
        let food = try sender.saveFood(milk(), id: nil)
        try send(sender.sharedItem(foodID: food.id!))
        let added = try XCTUnwrap(foods(receiver).first)
        XCTAssertEqual(
            FoodDraft(food: added, portions: try receiver.portions(foodID: added.id!)), milk())
        XCTAssertTrue(added.listed)
    }

    func testAMealWithARecipeArrivesTheSame() throws {
        let recipe = try recipe()
        let appleID = try sender.saveFood(apple, id: nil).id!
        let meal = try sender.createMeal(name: "Breakfast")
        try sender.addMealItem(mealID: meal.id!, foodID: recipe.recipeFoodId!, quantity: 2, unit: .serving)
        try sender.addMealItem(mealID: meal.id!, foodID: appleID, quantity: 150, unit: .base)

        try send(sender.sharedItem(mealID: meal.id!))

        let sent = try sender.reader.read { try MealDetail.fetch($0, meal: meal) }
        let added = try details(receiver)
        let addedMeal = try XCTUnwrap(added.first { !$0.meal.isRecipe })
        XCTAssertEqual(addedMeal.meal.name, "Breakfast")
        XCTAssertEqual(addedMeal.items.map(\.food.name), ["Shake", "Apple"])
        XCTAssertEqual(addedMeal.items.map(\.item.quantity), [2, 150])
        XCTAssertEqual(addedMeal.items.map(\.unit), [.serving, .base])
        XCTAssertEqual(addedMeal.items.map(\.totals), sent.items.map(\.totals))
        XCTAssertEqual(addedMeal.totalKcal, sent.totalKcal)
        XCTAssertTrue(addedMeal.canLog)

        let addedRecipe = try XCTUnwrap(added.first { $0.meal.isRecipe })
        XCTAssertEqual(addedRecipe.meal.servings, 3)
        XCTAssertEqual(addedRecipe.items.map(\.unit), [.portion(label: "1 cup", amount: 250), .serving])
        XCTAssertEqual(addedRecipe.recipeFood?.kcal, (1.5 * 125 + 190) / 3)
        XCTAssertEqual(try foods(receiver).filter(\.listed), [], "Ingredients go to Logged foods")
    }

    func testPreviewShowsTheValuesThatAreAdded() throws {
        let item = try sender.sharedItem(mealID: recipe().id!)
        try send(item)
        XCTAssertEqual(try details(receiver).first?.recipeFood?.nutrients, item.nutrients)
    }

    // MARK: Foods already saved

    func testTheSameFoodIsReusedAndListed() throws {
        let mine = try receiver.saveFood(milk(), id: nil)
        XCTAssertFalse(mine.listed)
        try send(sender.sharedItem(mealID: recipe().id!))
        XCTAssertEqual(try foods(receiver).filter { $0.name == "Milk" }, [mine], "Unchanged")

        try send(sender.sharedItem(foodID: XCTUnwrap(sender.food(barcode: "0012345678905")).id!))
        let after = try foods(receiver).filter { $0.name == "Milk" }
        XCTAssertEqual(after.map(\.id), [mine.id])
        XCTAssertEqual(after.map(\.listed), [true])
    }

    func testADifferentFoodWithTheSameCodeBecomesOneCopy() throws {
        let mine = try receiver.saveFood(milk(kcal: 64), id: nil)
        let myApple = try receiver.saveFood(
            FoodDraft(name: "My apple", source: .cnf, cnfID: 1001, basis: .g, per100OrServing: Nutrients(kcal: 60)), id: nil)
        let mineInRecipe = try receiver.createRecipe(name: "Mine")
        try receiver.addMealItem(mealID: mineInRecipe.id!, foodID: mine.id!, quantity: 100, unit: .base)
        let before = try details(receiver).first

        let shake = try sender.sharedItem(mealID: recipe().id!)
        let sentApple = try sender.sharedItem(foodID: sender.saveFood(apple, id: nil).id!)
        for _ in 1...2 {
            try send(shake)
            try send(sentApple)
        }

        let saved = try foods(receiver)
        XCTAssertEqual(saved.first { $0.id == mine.id }, mine)
        XCTAssertEqual(saved.first { $0.id == myApple.id }, myApple)
        XCTAssertEqual(try details(receiver).first, before)
        let copies = saved.filter { $0.name == "Milk" && $0.id != mine.id }
        XCTAssertEqual(copies.map(\.kcal), [50], "Sharing again uses the first copy")
        XCTAssertEqual(copies.map(\.barcode), [nil])
        let apples = saved.filter { $0.name == "Apple" }
        XCTAssertEqual(apples.map(\.kcal), [52])
        XCTAssertEqual(apples.map(\.cnfId), [nil])
        XCTAssertEqual(try details(receiver).filter { $0.meal.name == "Shake" }.count, 2, "A recipe is always new")
    }

    func testAFoodWithNoBrandOrCodeIsReused() throws {
        let barID = try sender.saveFood(bar, id: nil).id!
        for _ in 1...2 { try send(sender.sharedItem(foodID: barID)) }
        XCTAssertEqual(try foods(receiver).count, 1)

        // The serving label is what an amount means, so it counts.
        var halfBar = bar
        halfBar.servingLabel = "half a bar"
        try send(sender.sharedItem(foodID: sender.saveFood(halfBar, id: nil).id!))
        // And so do the portions.
        var cupOnly = milk(barcode: nil)
        try send(sender.sharedItem(foodID: sender.saveFood(cupOnly, id: nil).id!))
        cupOnly.portions.removeLast()
        try send(sender.sharedItem(foodID: sender.saveFood(cupOnly, id: nil).id!))
        XCTAssertEqual(try foods(receiver).map(\.name), ["Bar", "Bar", "Milk", "Milk"])
    }

    func testAFoodIsNeverMatchedToARecipe() throws {
        // A recipe's linked food has a name, no brand, and values per serving.
        let mine = try receiver.createRecipe(name: "Bar")
        let myBar = try receiver.saveFood(bar, id: nil)
        try receiver.addMealItem(mealID: mine.id!, foodID: myBar.id!, quantity: 1, unit: .serving)
        var plain = bar
        plain.servingLabel = nil
        try send(sender.sharedItem(foodID: sender.saveFood(plain, id: nil).id!))
        let linked = try XCTUnwrap(foods(receiver).first { $0.id == mine.recipeFoodId })
        XCTAssertEqual(linked.nutrients, plain.per100OrServing, "Otherwise it couldn't be matched")
        XCTAssertEqual(try foods(receiver).count, 3)
    }

    func testARepeatedRecipeOrFoodIsAddedOnce() throws {
        let recipe = try recipe()
        let barID = try XCTUnwrap(foods(sender).first { $0.name == "Bar" }?.id)
        let meal = try sender.createMeal(name: "Double")
        for quantity in [1, 0.5] {
            try sender.addMealItem(mealID: meal.id!, foodID: recipe.recipeFoodId!, quantity: quantity, unit: .serving)
        }
        try sender.addMealItem(mealID: meal.id!, foodID: barID, quantity: 1, unit: .serving)
        try send(sender.sharedItem(mealID: meal.id!))
        let added = try details(receiver)
        XCTAssertEqual(added.filter(\.meal.isRecipe).count, 1)
        XCTAssertEqual(added.first { !$0.meal.isRecipe }?.items.map(\.item.quantity), [1, 0.5, 1])
        XCTAssertEqual(try foods(receiver).filter { $0.name == "Bar" }.count, 1)
    }

    func testNamesAlreadyUsed() throws {
        try receiver.createMeal(name: "Brunch")
        XCTAssertTrue(try receiver.hasGroup(named: "brunch ", isRecipe: false))
        XCTAssertFalse(try receiver.hasGroup(named: "Brunch", isRecipe: true))
    }

    // MARK: Failures

    func testAnUnavailableIngredientInsideAMealsRecipeIsNamed() throws {
        let recipe = try recipe()
        let meal = try sender.createMeal(name: "Breakfast")
        try sender.addMealItem(mealID: meal.id!, foodID: recipe.recipeFoodId!, quantity: 1, unit: .serving)
        var noCup = milk()
        noCup.portions = []
        try sender.saveFood(noCup, id: XCTUnwrap(sender.food(barcode: "0012345678905")).id)
        XCTAssertTrue(try sender.reader.read { try MealDetail.fetch($0, meal: meal).canLog })

        XCTAssertThrowsError(try sender.sharedItem(mealID: meal.id!)) {
            XCTAssertEqual($0 as? SharedItemError, .unavailable(name: "Milk", group: "Shake"))
        }
    }

    func testAFailurePartwayAddsNothing() throws {
        let item = try sender.sharedItem(mealID: recipe().id!)
        try receiver.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER fail BEFORE INSERT ON food WHEN NEW.name = 'Bar'
                BEGIN SELECT RAISE(ABORT, 'test'); END
                """)
        }
        XCTAssertThrowsError(try send(item))
        XCTAssertEqual(try foods(receiver), [])
        XCTAssertEqual(try details(receiver), [])
        XCTAssertEqual(try receiver.reader.read { try Portion.fetchCount($0) }, 0)
    }
}
