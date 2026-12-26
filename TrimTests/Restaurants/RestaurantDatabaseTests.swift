import GRDB
import XCTest
@testable import Trim

/// Tests against the bundled `restaurants.sqlite`, built by
/// `tools/restaurants/build_restaurants.py`.
final class RestaurantDatabaseTests: XCTestCase {
    private var url: URL!
    private var restaurants: RestaurantDatabase!

    override func setUpWithError() throws {
        url = try XCTUnwrap(
            Bundle.main.url(forResource: "restaurants", withExtension: "sqlite"), "restaurants.sqlite isn't bundled")
        restaurants = try XCTUnwrap(RestaurantDatabase.openBundled())
    }

    private func read<T>(_ block: (Database) throws -> T) throws -> T {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
        defer { try? queue.close() }
        return try queue.read(block)
    }

    /// mg wins over a percent of the Daily Value, a percent alone is
    /// converted, and a negative value is unknown.
    func testPerServingPrefersMgAndDropsNegatives() {
        let item = RestaurantItem(
            id: 1, restaurant: "Test", category: "Test", name: "Item", servingGrams: nil, kcal: 100, fat: 1,
            saturatedFat: -1, transFat: 0, cholesterolMg: nil, sodiumMg: -5, carbs: 10, fiber: 1, sugars: 2,
            protein: 3, calciumMg: 200, potassiumMg: nil, ironMg: nil, calciumDV: 10, ironDV: 20,
            allergens: nil, note: nil)
        let values = item.perServing
        XCTAssertEqual(values.calcium, 200)
        XCTAssertEqual(try XCTUnwrap(values.iron), 3.6, accuracy: 1e-9)
        XCTAssertNil(values.saturatedFat)
        XCTAssertNil(values.sodium)
        XCTAssertEqual(values.transFat, 0)
    }

    /// Calories and macros only.
    private func core(_ values: Nutrients) -> Nutrients {
        Nutrients(kcal: values.kcal, protein: values.protein, fat: values.fat, carbs: values.carbs)
    }

    func testOpensReadOnlyWithDeleteJournal() throws {
        XCTAssertEqual(try read { try String.fetchOne($0, sql: "PRAGMA journal_mode") }, "delete")
        XCTAssertThrowsError(try read { try $0.execute(sql: "DELETE FROM restaurant_meta") })
    }

    func testListsEachRestaurantWithItsSource() throws {
        let names = try restaurants.restaurants().map(\.name)
        for name in ["Harvey's", "Subway", "Papa Johns", "Domino's", "Tim Hortons", "KFC", "Arby's", "Mary Brown's",
                     "East Side Mario's", "McDonald's"] {
            XCTAssertTrue(names.contains(name), "\(names)")
        }
        XCTAssertNotNil(try restaurants.meta()["built_at"].flatMap(AboutView.builtDate))
    }

    /// v10 moves foods with these brands to Logged foods, so each must be
    /// spelled as the bundled restaurant is, apostrophes included. Later
    /// restaurants needn't be in the list. If a bundled restaurant is later
    /// renamed or removed, skip its old name here; never edit
    /// `v10RestaurantBrands`, which is frozen with v10.
    func testV10BrandsAreBundledRestaurantNames() throws {
        let names = Set(try restaurants.restaurants().map(\.name))
        for brand in Migrations.v10RestaurantBrands {
            XCTAssertTrue(names.contains(brand), brand)
        }
    }

    func testKeepsEveryValueTheRestaurantReports() async throws {
        let burgerFound = try await restaurants.search("harveys angus burger")
        let burger = try XCTUnwrap(burgerFound.first)
        XCTAssertEqual(burger.name, "Angus Burger")
        XCTAssertEqual(burger.restaurant, "Harvey's")
        XCTAssertEqual(burger.category, "Burgers")
        XCTAssertEqual(burger.servingGrams, 157)
        XCTAssertEqual(burger.perServing, Nutrients(
            kcal: 410, protein: 18, fat: 23, carbs: 32, saturatedFat: 6, transFat: 1, cholesterol: 50,
            sodium: 700, fibre: 1, sugars: 3, potassium: 250, calcium: 75, iron: 3.5))
        XCTAssertEqual(burger.saturatedFat, 6)
        XCTAssertEqual(burger.transFat, 1)
        XCTAssertEqual(burger.cholesterolMg, 50)
        XCTAssertEqual(burger.sodiumMg, 700)
        XCTAssertEqual(burger.fiber, 1)
        XCTAssertEqual(burger.sugars, 3)
        XCTAssertEqual(burger.calciumMg, 75)
        XCTAssertEqual(burger.potassiumMg, 250)
        XCTAssertEqual(burger.ironMg, 3.5)
        XCTAssertNil(burger.calciumDV)
        XCTAssertEqual(burger.allergens, "Soy, Wheat")

        // Subway reports calcium and iron as a percent of the daily value.
        let wrapFound = try await restaurants.search("subway turkey breast wrap")
        let wrap = try XCTUnwrap(wrapFound.first)
        XCTAssertEqual(wrap.name, "Turkey Breast Wrap")
        XCTAssertEqual(wrap.kcal, 520)
        XCTAssertEqual(wrap.calciumDV, 10)
        XCTAssertEqual(wrap.ironDV, 20)
        XCTAssertNil(wrap.calciumMg)
        XCTAssertNotNil(wrap.note)
        // Converted with Health Canada's Daily Values: 1300 mg and 18 mg.
        XCTAssertEqual(try XCTUnwrap(wrap.perServing.calcium), 130, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(wrap.perServing.iron), 3.6, accuracy: 1e-9)
    }

    func testPizzaChainsKeepSizeCrustAndSlice() async throws {
        let feast = try await restaurants.search("dominos bbq chicken bacon medium parmesan stuffed")
        let pizza = try XCTUnwrap(feast.first)
        XCTAssertEqual(pizza.restaurant, "Domino's")
        XCTAssertEqual(pizza.name, "BBQ Chicken Bacon Pizza, Medium Parmesan Stuffed Crust (1/4 pizza, 2 slices)")
        XCTAssertEqual(pizza.servingGrams, 245)
        let values = pizza.perServing
        XCTAssertEqual(core(values), Nutrients(kcal: 720, protein: 36, fat: 36, carbs: 63))
        // Domino's gives no potassium, calcium or iron.
        XCTAssertNil(values.calcium)
        XCTAssertEqual(values.sodium, pizza.sodiumMg)
        XCTAssertEqual(pizza.sodiumMg, 1280)

        // A cell the guide prints wrong is left empty, not stored.
        let sauce = try await restaurants.search("dominos medium parmesan stuffed pizza sauce")
        let corrupted = try XCTUnwrap(sauce.first { $0.name.hasPrefix("12\" Medium Parmesan Stuffed Crust: Pizza Sauce") })
        XCTAssertEqual(corrupted.kcal, 10)
        XCTAssertNil(corrupted.fat)
        XCTAssertNil(corrupted.protein)

        let slice = try await restaurants.search("papa johns cheese pizza large original")
        let cheese = try XCTUnwrap(slice.first)
        XCTAssertEqual(cheese.name, "Cheese Pizza, Large Original Crust (1 slice of 8)")
        XCTAssertEqual(core(cheese.perServing), Nutrients(kcal: 290, protein: 11, fat: 10, carbs: 38))
        XCTAssertEqual(cheese.perServing.sodium, 710)
        XCTAssertNil(cheese.servingGrams)
        XCTAssertEqual(RestaurantMapper.draft(cheese).servingLabel, "1 serving")
    }

    func testTimHortonsKeepsSizesAndQuencherKindsApart() async throws {
        let coffees = try await restaurants.search("tim hortons double double medium")
        let coffee = try XCTUnwrap(coffees.first)
        XCTAssertEqual(coffees.count, 1)
        XCTAssertEqual(coffee.name, "Double Double Coffee - Medium")
        XCTAssertEqual(coffee.restaurant, "Tim Hortons")
        XCTAssertEqual(coffee.category, "Brewed Coffee")
        XCTAssertEqual(core(coffee.perServing), Nutrients(kcal: 200, protein: 2, fat: 13, carbs: 22))
        XCTAssertEqual(coffee.perServing.saturatedFat, 8)
        XCTAssertEqual(coffee.sodiumMg, 80)
        XCTAssertNil(coffee.servingGrams)

        // The guide gives the three kinds the same names.
        let quenchers = try await restaurants.search("tim hortons peach quencher small")
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: quenchers.map { ($0.name, $0.kcal) }),
            ["Sparkling Peach Quencher - Small": 50, "Peach Lemonade Quencher - Small": 90,
             "Frozen Peach Quencher - Small": 310])

        // A name on two lines, and a value the guide prints wrong.
        let lattes = try await restaurants.search("protein iced latte sugar free vanilla large")
        XCTAssertEqual(lattes.first?.name, "Protein Iced Latte with Sugar Free Vanilla Syrup - Large")
        XCTAssertEqual(lattes.first?.kcal, 220)
        let timbits = try await restaurants.search("snow ball timbit")
        let snowBall = try XCTUnwrap(timbits.first { $0.name == "Snow Ball Timbit" })
        XCTAssertEqual(snowBall.fat, 3.5)
        XCTAssertNil(snowBall.saturatedFat)
    }

    func testKFCNamesSayTheRecipeAndSize() async throws {
        let found = try await restaurants.search("kfc original recipe thigh")
        let thigh = try XCTUnwrap(found.first)
        XCTAssertEqual(thigh.name, "Original Recipe® Chicken Thigh")
        XCTAssertEqual(thigh.restaurant, "KFC")
        XCTAssertNil(thigh.servingGrams)
        XCTAssertEqual(thigh.perServing, Nutrients(
            kcal: 230, protein: 12, fat: 17, carbs: 7, saturatedFat: 3, transFat: 0.1, cholesterol: 70,
            sodium: 680, fibre: 0, sugars: 1))

        // Only the guide's French table has the Maxi size.
        let fries = try await restaurants.search("kfc french fries")
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: fries.map { ($0.name, $0.kcal) }),
            ["Seasoned French Fries (Individual)": 310, "Seasoned French Fries (Maxi)": 400,
             "Seasoned French Fries (Large)": 1320])

        // Printed as a range of calories, so it's left out.
        let twisters = try await restaurants.search("kfc twister")
        XCTAssertEqual(twisters.map(\.name), ["Zinger Twister"])
    }

    func testArbysKeepsAllergensAndLeavesMisprintsOut() async throws {
        let found = try await restaurants.search("arbys classic roast beef")
        let beef = try XCTUnwrap(found.first)
        XCTAssertEqual(beef.name, "Classic Roast Beef")
        XCTAssertEqual(beef.restaurant, "Arby's")
        XCTAssertEqual(beef.servingGrams, 154)
        XCTAssertEqual(beef.allergens, "Sesame Seeds, Wheat")
        XCTAssertEqual(beef.perServing, Nutrients(
            kcal: 350, protein: 22, fat: 14, carbs: 35, saturatedFat: 5, transFat: 1, cholesterol: 50,
            sodium: 960, fibre: 1, sugars: 5))

        // A drink has a cup size, not a weight.
        let drinks = try await restaurants.search("arbys sprite large")
        XCTAssertEqual(drinks.first?.name, "Sprite® - Large (30 oz)")
        XCTAssertEqual(drinks.first?.sodiumMg, 160)
        XCTAssertNil(drinks.first?.servingGrams)

        // The guide prints another item's values for the large size.
        let sticks = try await restaurants.search("arbys mozzarella sticks")
        XCTAssertEqual(
            Set(sticks.map(\.name)), ["Mozzarella Sticks - Snack (2)", "Mozzarella Sticks – Regular (4)"])

        let shakes = try await restaurants.search("arbys vanilla shake")
        let shake = try XCTUnwrap(shakes.first { $0.name == "Vanilla Shake 16 oz" })
        XCTAssertEqual(shake.kcal, 470)
        XCTAssertNil(shake.protein)
        let sauces = try await restaurants.search("arbys marinara sauce")
        let marinara = try XCTUnwrap(sauces.first { $0.name == "Marinara Sauce" })
        XCTAssertEqual(marinara.kcal, 20)
        XCTAssertNil(marinara.carbs)
    }

    func testMaryBrownsSharedItemsArePerServing() async throws {
        let found = try await restaurants.search("mary browns big mary")
        let burger = try XCTUnwrap(found.first { $0.name == "Big Mary" })
        XCTAssertEqual(burger.restaurant, "Mary Brown's")
        XCTAssertEqual(burger.servingGrams, 249)
        XCTAssertEqual(burger.perServing, Nutrients(
            kcal: 596, protein: 33, fat: 31.7, carbs: 44.3, saturatedFat: 4, transFat: 0.6, cholesterol: 72,
            sodium: 655, fibre: 1.9, sugars: 3.5))

        // The values are for one of the two servings, and the name says so.
        let boxes = try await restaurants.search("mary browns 4 pc")
        let box = try XCTUnwrap(boxes.first {
            $0.name == "4 PC Chicken: Thigh, Drum, Wing, and Side Breast (1 of 2 servings)"
        })
        XCTAssertEqual(box.servingGrams, 230)
        XCTAssertEqual(box.kcal, 366)

        // The table prints 437.0 g of fat.
        let taters = try await restaurants.search("mary browns taters large")
        let large = try XCTUnwrap(taters.first)
        XCTAssertEqual(large.name, "Taters (Large, 1 of 2 servings)")
        XCTAssertEqual(large.kcal, 840)
        XCTAssertNil(large.fat)
        XCTAssertNotNil(large.note)

        // Three more misprints.
        let bigBoxes = try await restaurants.search("mary browns 13 pc")
        let bigBox = try XCTUnwrap(bigBoxes.first { $0.name.hasPrefix("13 PC Chicken") })
        XCTAssertEqual(bigBox.kcal, 420)
        XCTAssertNil(bigBox.perServing.saturatedFat)
        let popIns = try await restaurants.search("mary browns chicken pop-ins kids")
        let kidsPopIns = try XCTUnwrap(popIns.first { $0.name == "Chicken Pop-ins (Kids)" })
        XCTAssertEqual(kidsPopIns.kcal, 151)
        XCTAssertNil(kidsPopIns.perServing.fibre)
        let pies = try await restaurants.search("mary browns apple pies")
        let pie = try XCTUnwrap(pies.first { $0.name == "Apple Pies" })
        XCTAssertEqual(pie.kcal, 236)
        XCTAssertNil(pie.fat)
    }

    func testEastSideMariosNamesSayTheSizeAndMenu() async throws {
        let pizzas = try await restaurants.search("east side marios hawaiian heat")
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: pizzas.map { ($0.name, $0.kcal) }),
            ["Hawaiian Heat Pizza (10\")": 1090, "Hawaiian Heat Pizza (14\")": 1890])

        let found = try await restaurants.search("east side marios mozzarella sticks")
        let sticks = try XCTUnwrap(found.first { $0.name == "Mozzarella Sticks" })
        XCTAssertEqual(sticks.restaurant, "East Side Mario's")
        XCTAssertEqual(sticks.servingGrams, 311)
        XCTAssertEqual(sticks.allergens, "Milk, Wheat")
        XCTAssertEqual(sticks.perServing, Nutrients(
            kcal: 800, protein: 25, fat: 49, carbs: 65, saturatedFat: 18, transFat: 0.5, cholesterol: 60,
            sodium: 2310, fibre: 3, sugars: 8, potassium: 400, calcium: 800, iron: 3.5))

        // The same pasta for dinner and for lunch.
        let pastas = try await restaurants.search("east side marios tetrazzini")
        XCTAssertEqual(pastas.first { $0.name == "Linguine Chicken Tetrazzini" }?.kcal, 950)
        XCTAssertEqual(pastas.first { $0.name == "Linguine Chicken Tetrazzini (lunch)" }?.kcal, 570)

        // The page prints the values of 1 piece for the takeout 2 pieces.
        let cakes = try await restaurants.search("east side marios funnel cake delivery")
        XCTAssertEqual(cakes.map(\.name), ["Funnel Cake - 1 pc (Take-Out & Delivery) (Select Locations)"])

        // The page prints grams of alcohol as their protein.
        let sangrias = try await restaurants.search("east side marios sangria")
        XCTAssertEqual(Set(sangrias.map(\.kcal)), [160, 470, 340])
        XCTAssertTrue(sangrias.allSatisfy { $0.protein == nil })
    }

    func testMcDonaldsKeepsSizesAndVolumesApart() async throws {
        // Each size is an item. The small fries are listed twice on the page.
        let fries = try await restaurants.search("mcdonalds world famous fries")
        XCTAssertEqual(fries.map(\.name).sorted(), [
            "World Famous Fries - Large", "World Famous Fries - Medium", "World Famous Fries - Mini",
            "World Famous Fries - Small"])
        let mediumFound = try await restaurants.search("mcdonalds fries medium")
        let medium = try XCTUnwrap(mediumFound.first)
        XCTAssertEqual(medium.name, "World Famous Fries - Medium")
        XCTAssertEqual(medium.restaurant, "McDonald's")
        XCTAssertEqual(medium.category, "Snacks & Sides")
        XCTAssertEqual(medium.servingGrams, 110)
        XCTAssertEqual(medium.perServing, Nutrients(
            kcal: 350, protein: 4, fat: 17, carbs: 46, saturatedFat: 2, transFat: 0.2, cholesterol: 0,
            sodium: 260, fibre: 4, sugars: 0, calcium: 20, iron: 0.75))
        let large = try XCTUnwrap(fries.first { $0.name == "World Famous Fries - Large" })
        XCTAssertEqual(large.kcal, 560)
        XCTAssertEqual(large.servingGrams, 178)

        // A drink's serving is a volume, so it's in the name and not in grams.
        let colas = try await restaurants.search("mcdonalds coca cola large")
        let cola = try XCTUnwrap(colas.first { $0.name == "Coca-Cola - Large (860 mL)" }, "\(colas.map(\.name))")
        XCTAssertNil(cola.servingGrams)
        XCTAssertEqual(cola.kcal, 280)
        XCTAssertEqual(cola.sodiumMg, 65)

        // The values are for the whole box.
        let nuggets = try await restaurants.search("mcdonalds 20 chicken mcnuggets")
        let box = try XCTUnwrap(nuggets.first { $0.name == "20 Chicken McNuggets (whole box, serves 2)" },
                                "\(nuggets.map(\.name))")
        XCTAssertEqual(box.servingGrams, 318)
        XCTAssertEqual(box.kcal, 830)
        XCTAssertTrue(nuggets.contains { $0.name == "20 Garlic & Black Pepper Chicken McNuggets (whole box)" })

        // The page's potassium leaves out some ingredients, so no item has it.
        let withPotassium = try read {
            try Int.fetchOne($0, sql: """
                SELECT COUNT(*) FROM restaurant_item i JOIN restaurant r ON r.id = i.restaurant_id
                WHERE r.name = 'McDonald''s' AND i.potassium_mg IS NOT NULL
                """)
        }
        XCTAssertEqual(withPotassium, 0)

        let smoothies = try await restaurants.search("mcdonalds smoothie")
        XCTAssertEqual(smoothies.count, 9)
        XCTAssertTrue(smoothies.allSatisfy { $0.name.contains("with Yogurt") }, "\(smoothies.map(\.name))")

        // The page's poutines have more carbs than fries of the same weight.
        let poutines = try await restaurants.search("mcdonalds poutine")
        XCTAssertTrue(poutines.isEmpty, "\(poutines.map(\.name))")

        // The Happy Meal's values are for its wrap.
        let wraps = try await restaurants.search("mcdonalds happy meal")
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: wraps.map { ($0.name, $0.kcal) }),
            ["Chicken Snack Wrap with Crispy Chicken (Happy Meal, wrap only)": 290,
             "Chicken Snack Wrap with Grilled Chicken (Happy Meal, wrap only)": 220])

        let burgers = try await restaurants.search("mcdonalds big mac")
        XCTAssertEqual(burgers.first { $0.name == "Big Mac" }?.allergens,
                       "Egg, Milk, Mustard, Sesame Seeds, Soy, Wheat")
    }

    func testSearchMatchesEveryWordAsAPrefix() async throws {
        let items = try await restaurants.search("subway pick")
        XCTAssertFalse(items.isEmpty)
        for item in items {
            XCTAssertEqual(item.restaurant, "Subway")
            XCTAssertTrue("\(item.name) \(item.category)".lowercased().contains("pick"), item.name)
        }
        let apostrophe = try await restaurants.search("harvey's frings")
        XCTAssertEqual(apostrophe.first?.name, "Frings®")
        let none = try await restaurants.search("  ")
        XCTAssertTrue(none.isEmpty)
    }

    func testDraftIsPerServingWithTheRestaurantAsBrand() async throws {
        let itemFound = try await restaurants.search("harveys angus burger")
        let item = try XCTUnwrap(itemFound.first)
        let draft = RestaurantMapper.draft(item)
        XCTAssertEqual(draft.name, "Angus Burger")
        XCTAssertEqual(draft.brand, "Harvey's")
        XCTAssertEqual(draft.source, .manual)
        XCTAssertEqual(draft.basis, .serving)
        XCTAssertEqual(draft.servingLabel, "1 serving (157 g)")
        XCTAssertEqual(draft.per100OrServing, item.perServing)
        XCTAssertNil(draft.barcode)
    }

    func testAHitIsSavedWhenAFoodHasItsNameAndRestaurant() async throws {
        let database = try AppDatabase.inMemory()
        let items = try await restaurants.search("harveys angus burger")
        let burger = try XCTUnwrap(items.first)
        XCTAssertTrue(RestaurantDatabase.hits(items, database: database).allSatisfy { $0.saved == nil })

        var draft = RestaurantMapper.draft(burger)
        draft.name = "ANGUS burger"
        let saved = try database.saveFood(draft, id: nil)
        let hits = RestaurantDatabase.hits(items, database: database)
        XCTAssertEqual(hits.first?.saved?.id, saved.id)
        XCTAssertTrue(hits.dropFirst().allSatisfy { $0.saved == nil })
    }
}
