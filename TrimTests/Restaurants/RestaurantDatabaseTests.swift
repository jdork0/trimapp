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
                     "East Side Mario's", "McDonald's", "Landmark Cinemas", "Starbucks", "Pizza Pizza",
                     "Mucho Burrito", "Burger King", "Popeyes", "Booster Juice", "Dairy Queen", "Kelseys",
                     "White Spot", "BeaverTails", "Boston Pizza", "A&W", "Jack Astor's", "Lone Star Texas Grill",
                     "Swiss Chalet", "Wendy's", "Second Cup", "Teriyaki Experience", "Montana's",
                     "Original Joe's", "The Burger's Priest", "St-Hubert", "Panago", "Edo Japan",
                     "The Keg", "New York Fries", "Thai Express", "Manchu Wok", "Cactus Club Cafe", "Cora"] {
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

    func testLandmarkNamesSayTheServing() async throws {
        let popcorns = try await restaurants.search("landmark popcorn medium")
        let popcorn = try XCTUnwrap(popcorns.first { $0.name == "Popcorn - Medium" }, "\(popcorns.map(\.name))")
        XCTAssertEqual(popcorn.restaurant, "Landmark Cinemas")
        XCTAssertEqual(popcorn.category, "Popcorn")
        XCTAssertEqual(popcorn.servingGrams, 144)
        XCTAssertEqual(popcorn.ironDV, 20)
        XCTAssertEqual(core(popcorn.perServing), Nutrients(kcal: 770, protein: 12, fat: 48, carbs: 75))
        XCTAssertEqual(popcorn.sodiumMg, 1230)

        // A drink's serving is a volume, so it's in the name and not in grams.
        let colas = try await restaurants.search("landmark coca cola large")
        let cola = try XCTUnwrap(colas.first { $0.name == "Coca-Cola® - Large (946 mL)" }, "\(colas.map(\.name))")
        XCTAssertNil(cola.servingGrams)
        XCTAssertEqual(cola.kcal, 520)

        // The values are for one serving, not the bag.
        let peaches = try await restaurants.search("landmark fuzzy peach")
        XCTAssertEqual(peaches.map(\.name), ["Fuzzy Peach (40 g of 185 g)"])
        XCTAssertEqual(peaches.first?.servingGrams, 40)

        // The table prints half a slice's nutrients next to a slice's calories.
        let slices = try await restaurants.search("landmark cheese pizza slice")
        let slice = try XCTUnwrap(slices.first { $0.name == "Cheese Pizza Slice" })
        XCTAssertEqual(slice.kcal, 460)
        XCTAssertNil(slice.fat)
        XCTAssertNotNil(slice.note)

        // The calories are for a third of the box, so it's left out.
        let smarties = try await restaurants.search("landmark smarties")
        XCTAssertTrue(smarties.isEmpty, "\(smarties.map(\.name))")
    }

    func testPizzaPizzaNamesSayTheSizeAndServing() async throws {
        let pizzas = try await restaurants.search("pizza pizza meat supreme")
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: pizzas.filter { $0.restaurant == "Pizza Pizza" }.map { ($0.name, $0.kcal) }),
            ["Meat Supreme Pizza, Small (1 slice of 6)": 250, "Meat Supreme Pizza, Medium (1 slice of 8)": 260,
             "Meat Supreme Pizza, Large (1 slice of 10)": 290, "Meat Supreme Pizza, X-Large (1 slice of 12)": 310])
        let small = try XCTUnwrap(pizzas.first { $0.name == "Meat Supreme Pizza, Small (1 slice of 6)" })
        XCTAssertEqual(small.category, "Small Pizza")
        XCTAssertNil(small.servingGrams)
        XCTAssertEqual(small.calciumDV, 15)
        XCTAssertEqual(small.ironDV, 15)
        XCTAssertEqual(core(small.perServing), Nutrients(kcal: 250, protein: 13, fat: 11, carbs: 24))
        XCTAssertEqual(small.saturatedFat, 4.5)
        XCTAssertEqual(small.sodiumMg, 760)

        // The serving column is a weight for some products and a count for others.
        let calzones = try await restaurants.search("pizza pizza cheese calzone")
        XCTAssertEqual(calzones.first { $0.name == "Cheese Calzone" }?.servingGrams, 426)
        let wings = try await restaurants.search("pizza pizza classic wings")
        let wing = try XCTUnwrap(wings.first { $0.name == "Classic Wings (5 pieces)" }, "\(wings.map(\.name))")
        XCTAssertNil(wing.servingGrams)

        // The saved copy drops this value's decimal point.
        let poutines = try await restaurants.search("pizza pizza large poutine")
        XCTAssertEqual(poutines.first { $0.name == "Large Poutine (1/2 poutine)" }?.cholesterolMg, 27.5)

        // The site's values contradict the calories.
        let stuffed = try await restaurants.search("pizza pizza large classic stuffed crust")
        let slice = try XCTUnwrap(
            stuffed.first { $0.name == "Large Classic Stuffed Crust Pizza (1 slice of 10)" }, "\(stuffed.map(\.name))")
        XCTAssertEqual(slice.kcal, 320)
        XCTAssertNil(slice.carbs)
        XCTAssertNotNil(slice.note)
    }

    func testMuchoBurritoNamesSayWhatTheIngredientIsFor() async throws {
        let chicken = try await restaurants.search("mucho burrito grilled chicken")
        let small = try XCTUnwrap(
            chicken.first { $0.name == "Grilled Chicken, Small Burrito" }, "\(chicken.map(\.name))")
        XCTAssertEqual(small.restaurant, "Mucho Burrito")
        XCTAssertEqual(small.category, "Small Burrito")
        XCTAssertEqual(small.servingGrams, 75)
        XCTAssertEqual(core(small.perServing), Nutrients(kcal: 80, protein: 13.3, fat: 2.1, carbs: 2.2))
        // The sheet's "Salt" is sodium in grams.
        XCTAssertEqual(small.sodiumMg, 601.7)

        // The sheet leaves out a taco's carbs; the same portion is in a kids burrito.
        let taco = try XCTUnwrap(chicken.first { $0.name == "Grilled Chicken, Taco" }, "\(chicken.map(\.name))")
        XCTAssertEqual(taco.carbs, 1.4)
        XCTAssertNotNil(taco.note)

        // The sheet's other values contradict the calories.
        let rancho = try await restaurants.search("mucho burrito spicy rancho")
        let sauce = try XCTUnwrap(rancho.first { $0.name == "Spicy Rancho, Small Burrito" }, "\(rancho.map(\.name))")
        XCTAssertEqual(sauce.kcal, 15)
        XCTAssertNil(sauce.carbs)
        XCTAssertNotNil(sauce.note)
    }

    func testBurgerKingHasTheValuesThePageDisplays() async throws {
        // The data also has the values without sauces and toppings (515 kcal).
        let whoppers = try await restaurants.search("burger king whopper")
        let whopper = try XCTUnwrap(whoppers.first { $0.name == "Whopper®" }, "\(whoppers.map(\.name))")
        XCTAssertEqual(whopper.restaurant, "Burger King")
        XCTAssertEqual(whopper.category, "Flame Grilled")
        XCTAssertEqual(whopper.allergens, "Eggs, Soy, Wheat, Sesame, Gluten")
        XCTAssertEqual(whopper.perServing, Nutrients(
            kcal: 710, protein: 33, fat: 43, carbs: 50, saturatedFat: 13, transFat: 1.5, cholesterol: 95,
            sodium: 1150, fibre: 4, sugars: 13))
        // The data's weights aren't on the page, and many are impossible.
        XCTAssertNil(whopper.servingGrams)

        // Rounded as the page rounds it.
        let burgers = try await restaurants.search("burger king roadhouse burger")
        let roadhouse = try XCTUnwrap(burgers.first { $0.name == "Roadhouse Burger" }, "\(burgers.map(\.name))")
        XCTAssertEqual(roadhouse.kcal, 425)
        XCTAssertEqual(roadhouse.saturatedFat, 8.4)

        // Listed in two of the menu's sections.
        let hamburgers = try await restaurants.search("burger king hamburger")
        XCTAssertEqual(hamburgers.filter { $0.name == "Hamburger" }.count, 1)

        // The page gives no cholesterol for it.
        let dips = try await restaurants.search("burger king marinara")
        let marinara = try XCTUnwrap(dips.first { $0.name == "Marinara Sauce Dip Cup" }, "\(dips.map(\.name))")
        XCTAssertNil(marinara.cholesterolMg)
    }

    func testPopeyesNamesSayThePortionAndLeaveMisprintsOut() async throws {
        let thighs = try await restaurants.search("popeyes thigh classic")
        let thigh = try XCTUnwrap(thighs.first)
        XCTAssertEqual(thigh.name, "Chicken Thigh - Classic (1 piece)")
        XCTAssertEqual(thigh.restaurant, "Popeyes")
        XCTAssertNil(thigh.servingGrams)
        XCTAssertEqual(thigh.perServing, Nutrients(
            kcal: 330, protein: 27, fat: 21, carbs: 9, saturatedFat: 6, transFat: 0.2, cholesterol: 130,
            sodium: 900, fibre: 0, sugars: 1))

        // The guide lists the same flavours for wings with and without bones.
        let wings = try await restaurants.search("popeyes honey garlic")
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: wings.map { ($0.name, $0.kcal) }),
            ["Honey Garlic Wings (6 pieces)": 560, "Boneless Honey Garlic Wings (6 pieces)": 600])

        // The guide prints less sodium for the Large than for the Medium.
        let fries = try await restaurants.search("popeyes cajun fries")
        XCTAssertEqual(fries.count, 3, "\(fries.map(\.name))")
        let large = try XCTUnwrap(fries.first { $0.name == "Cajun Fries (Large)" })
        XCTAssertEqual(large.kcal, 1200)
        XCTAssertNil(large.sodiumMg)
        XCTAssertNotNil(large.note)
    }

    /// The bundled item with exactly this name, found by searching for it.
    private func item(_ name: String, searching text: String) async throws -> RestaurantItem {
        let found = try await restaurants.search(text)
        return try XCTUnwrap(found.first { $0.name == name }, "\(found.map(\.name))")
    }

    func testBoosterJuiceNamesSayTheVolumeAndLeaveMisprintsOut() async throws {
        let smoothie = try await item(
            "Nuttin' Better Smoothie - Regular (710 mL)", searching: "booster juice nuttin better regular")
        XCTAssertEqual(smoothie.restaurant, "Booster Juice")
        XCTAssertNil(smoothie.servingGrams)
        XCTAssertEqual(smoothie.perServing, Nutrients(
            kcal: 770, protein: 39, fat: 27, carbs: 100, saturatedFat: 6, transFat: 0, cholesterol: 45,
            sodium: 400, fibre: 5, sugars: 66, potassium: 800, calcium: 350, iron: 4))

        // The guide prints 0 mg of cholesterol, which cheese can't have.
        let panini = try await item("Grilled Cheese Panini", searching: "booster juice grilled cheese")
        XCTAssertEqual(panini.kcal, 510)
        XCTAssertNil(panini.cholesterolMg)
        XCTAssertNotNil(panini.note)
    }

    func testDairyQueenReadsTheRowThatIsACellShort() async throws {
        let poutine = try await item("Poutine, Large", searching: "dairy queen poutine large")
        XCTAssertEqual(poutine.restaurant, "Dairy Queen")
        XCTAssertEqual(poutine.allergens, "Milk, Soy, Wheat, Sulphites")
        XCTAssertEqual(poutine.perServing, Nutrients(
            kcal: 970, protein: 19, fat: 44, carbs: 129, saturatedFat: 9, transFat: 0.2, cholesterol: 45,
            sodium: 3240, fibre: 12, sugars: 2))

        // The page leaves out its total fat, not the saturated fat after it.
        let pizza = try await item(
            "DQ Treatzza Pizza - Skor® - Whole Pizza", searching: "dairy queen treatzza skor whole")
        XCTAssertEqual(pizza.kcal, 1410)
        XCTAssertNil(pizza.fat)
        XCTAssertEqual(pizza.saturatedFat, 36)
        XCTAssertEqual(pizza.protein, 23)
    }

    func testKelseysKeepsLunchApartAndMissingPotassiumEmpty() async throws {
        let burger = try await item("1978 Burger", searching: "kelseys 1978 burger")
        XCTAssertEqual(burger.restaurant, "Kelseys")
        XCTAssertEqual(burger.servingGrams, 357)
        XCTAssertEqual(burger.perServing, Nutrients(
            kcal: 820, protein: 34, fat: 62, carbs: 43, saturatedFat: 24, transFat: 0.3, cholesterol: 165,
            sodium: 1000, fibre: 3, sugars: 5, potassium: 750, calcium: 125, iron: 6))

        let wrap = try await item("Chicken Caesar Wrap", searching: "kelseys chicken caesar wrap")
        XCTAssertEqual(wrap.kcal, 1110)
        let lunch = try await item("Chicken Caesar Wrap (lunch)", searching: "kelseys chicken caesar wrap lunch")
        XCTAssertEqual(lunch.kcal, 980)

        let bun = try await item("Gluten Friendly Bun", searching: "kelseys gluten friendly bun")
        XCTAssertEqual(bun.kcal, 250)
        XCTAssertNil(bun.potassiumMg)
    }

    func testMontanasSaysWhichCaesarSaladAndWhatIsApart() async throws {
        let ribs = try await item("Pork Back Ribs", searching: "montana's pork back ribs")
        XCTAssertEqual(ribs.restaurant, "Montana's")
        XCTAssertEqual(ribs.servingGrams, 252)
        XCTAssertEqual(ribs.perServing, Nutrients(
            kcal: 720, protein: 51, fat: 48, carbs: 17, saturatedFat: 17, transFat: 0.4, cholesterol: 180,
            sodium: 1880, fibre: 2, sugars: 10, potassium: 700, calcium: 125, iron: 3))
        XCTAssertEqual(ribs.note, "The page lists sides separately.")

        let main = try await item("Caesar Salad (main size)", searching: "montanas caesar salad main")
        XCTAssertEqual(main.kcal, 540)
        let side = try await item("Caesar Salad (side)", searching: "montanas caesar salad side")
        XCTAssertEqual(side.kcal, 230)
    }

    func testOriginalJoesKeepsSizesApartAndLeavesAMisprintEmpty() async throws {
        let rings = try await item("Onion Rings", searching: "original joes onion rings")
        XCTAssertEqual(rings.restaurant, "Original Joe's")
        XCTAssertEqual(rings.kcal, 790)
        let side = try await item("Onion Rings (side)", searching: "original joes onion rings side")
        XCTAssertEqual(side.kcal, 510)

        let pie = try await item("Dirt Pie", searching: "original joes dirt pie")
        XCTAssertEqual(pie.kcal, 960)
        XCTAssertNil(pie.perServing.transFat)
    }

    func testBurgersPriestTellsABurgerFromItsTopping() async throws {
        let burger = try await item("The Option", searching: "burgers priest the option")
        XCTAssertEqual(burger.restaurant, "The Burger's Priest")
        XCTAssertEqual(burger.kcal, 880)
        let topping = try await item("The Option (topping)", searching: "burgers priest option topping")
        XCTAssertEqual(topping.kcal, 330)
    }

    func testStHubertKeepsOnlyMineralsWhoseUnitIsClear() async throws {
        let chicken = try await item("Rotisserie chicken – Breast", searching: "st-hubert rotisserie chicken breast")
        XCTAssertEqual(chicken.restaurant, "St-Hubert")
        XCTAssertEqual(core(chicken.perServing), Nutrients(kcal: 400, protein: 56, fat: 19, carbs: 0))
        XCTAssertEqual(chicken.calciumDV, 2)
        XCTAssertEqual(chicken.ironDV, 20)
        XCTAssertNil(chicken.potassiumMg)

        let quesadillas = try await item(
            "Rotisserie chicken quesadillas", searching: "st hubert rotisserie chicken quesadillas")
        XCTAssertEqual(quesadillas.kcal, 903)
        XCTAssertNil(quesadillas.perServing.calcium)
        XCTAssertNil(quesadillas.perServing.fat)
    }

    func testPanagoSaysTheCrustAndWhatAServingIs() async throws {
        let slice = try await item(
            "Cheese Pizza, Thin Crust (1 medium slice)", searching: "panago cheese pizza thin crust")
        XCTAssertEqual(slice.restaurant, "Panago")
        XCTAssertEqual(slice.servingGrams, 74)
        XCTAssertEqual(core(slice.perServing), Nutrients(kcal: 170, protein: 10, fat: 6, carbs: 18))
        XCTAssertEqual(slice.allergens, "Milk, Wheat and Gluten")
        XCTAssertNil(slice.cholesterolMg)

        // The site's carbs miss the honey.
        let honey = try await item(
            "Hot Honey Brooklyn Pepperoni Pizza, Original Crust (1 medium slice)",
            searching: "panago hot honey brooklyn pepperoni original")
        XCTAssertEqual(honey.kcal, 350)
        XCTAssertNil(honey.perServing.carbs)
        XCTAssertEqual(honey.sugars, 27)
    }

    func testEdoJapanCountsSushiInPieces() async throws {
        let rolls = try await item("Dynamite Rolls (8 pieces)", searching: "edo japan dynamite rolls 8")
        XCTAssertEqual(rolls.restaurant, "Edo Japan")
        XCTAssertEqual(core(rolls.perServing), Nutrients(kcal: 364.4, protein: 9.1, fat: 12.1, carbs: 54.9))
        XCTAssertNil(rolls.servingGrams)

        let tofu = try await item("Tofu Teriyaki Rice Meal", searching: "edo japan tofu teriyaki")
        XCTAssertEqual(tofu.servingGrams, 332)
        XCTAssertNil(tofu.perServing.fat)
        XCTAssertEqual(tofu.saturatedFat, 2.1)
    }

    func testTheKegKeepsLunchRepeatsOnce() async throws {
        let sirloin = try await item("Grilled Top Sirloin (6 oz)", searching: "the keg grilled top sirloin 6 oz")
        XCTAssertEqual(sirloin.restaurant, "The Keg")
        XCTAssertEqual(sirloin.servingGrams, 220)
        XCTAssertEqual(core(sirloin.perServing), Nutrients(kcal: 300, protein: 39, fat: 11, carbs: 7))
        XCTAssertEqual(sirloin.calciumDV, 5)
        XCTAssertEqual(sirloin.ironDV, 29)

        let lunch = try await item("Prime Rib Sandwich (lunch menu)", searching: "the keg prime rib sandwich lunch")
        XCTAssertEqual(lunch.kcal, 1350)
        let dinner = try await item("Prime Rib Sandwich (dinner menu)", searching: "the keg prime rib sandwich dinner")
        XCTAssertEqual(dinner.kcal, 1280)
    }

    func testNewYorkFriesTellsASideFromAnExtra() async throws {
        let poutine = try await item("Classic Poutine, Regular", searching: "new york fries classic poutine regular")
        XCTAssertEqual(poutine.restaurant, "New York Fries")
        XCTAssertEqual(poutine.servingGrams, 600)
        XCTAssertEqual(poutine.perServing, Nutrients(
            kcal: 1420, protein: 39, fat: 81, carbs: 132, saturatedFat: 28, transFat: 0.2, cholesterol: 115,
            sodium: 1510, fibre: 10, sugars: 4, potassium: 2650, calcium: 1150, iron: 3.5))
        XCTAssertEqual(poutine.allergens, "Milk, Soy, Sulphites")

        let side = try await item("Gravy (side)", searching: "new york fries gravy side")
        XCTAssertEqual(side.kcal, 45)
        let extra = try await item("Gravy (extra, 1 pump)", searching: "new york fries gravy extra")
        XCTAssertEqual(extra.kcal, 15)
    }

    func testThaiExpressSwapsSugarsAndFibreBack() async throws {
        let padThai = try await item("Pad Thaï, Sauce & Vegetables", searching: "thai express pad thai sauce")
        XCTAssertEqual(padThai.restaurant, "Thai Express")
        XCTAssertEqual(padThai.servingGrams, 281)
        XCTAssertEqual(core(padThai.perServing), Nutrients(kcal: 420, protein: 5, fat: 29, carbs: 37))
        XCTAssertEqual(padThai.sugars, 25)

        // The guide prints 2 g of sugars and 13 g of fibre.
        let cashew = try await item(
            "Stir-Fry Cashew, Sauce & Vegetables", searching: "thai express stir-fry cashew")
        XCTAssertEqual(cashew.sugars, 13)
        XCTAssertEqual(cashew.perServing.fibre, 2)

        // Swapped back, its sugars and fibre would be more than its carbs.
        let soya = try await item(
            "Stir-Fry Soya Garlic, Sauce & Vegetables (gluten friendly & vegan)",
            searching: "thai express stir-fry soya garlic vegan")
        XCTAssertNil(soya.sugars)
        XCTAssertEqual(soya.perServing.fibre, 5)
    }

    func testManchuWokNamesSayTheOunces() async throws {
        let soup = try await item("Beef Noodle Soup", searching: "manchu wok beef noodle soup")
        XCTAssertEqual(soup.restaurant, "Manchu Wok")
        XCTAssertEqual(soup.servingGrams, 740)
        XCTAssertEqual(core(soup.perServing), Nutrients(kcal: 400, protein: 27, fat: 12, carbs: 44))
        XCTAssertEqual(soup.allergens, "Tree Nuts, Soy, Wheat")

        // The guide prints 1115 mg of cholesterol, but 75 mg for 10 oz.
        let noodles = try await item("Shanghai Noodles (16 oz)", searching: "manchu wok shanghai noodles 16")
        XCTAssertEqual(noodles.kcal, 760)
        XCTAssertNil(noodles.servingGrams)
        XCTAssertNil(noodles.cholesterolMg)
    }

    func testCactusClubLeavesContradictingValuesEmpty() async throws {
        let trio = try await item("Ravioli & Prawn Trio", searching: "cactus club ravioli prawn")
        XCTAssertEqual(trio.restaurant, "Cactus Club Cafe")
        XCTAssertEqual(trio.servingGrams, 199)
        XCTAssertEqual(core(trio.perServing), Nutrients(kcal: 560, protein: 17, fat: 45, carbs: 19))

        // The guide prints 3 g of trans fat in 0.4 g of fat.
        let salsa = try await item("Fire Roasted Salsa", searching: "cactus club fire roasted salsa")
        XCTAssertEqual(salsa.perServing.fat, 0.4)
        XCTAssertNil(salsa.perServing.transFat)
    }

    func testCoraSaysWhenToastIsNotCounted() async throws {
        let omelette = try await item("Western Omelette", searching: "cora western omelette")
        XCTAssertEqual(omelette.restaurant, "Cora")
        XCTAssertEqual(omelette.perServing, Nutrients(
            kcal: 720, protein: 35, fat: 45, carbs: 45, saturatedFat: 9, transFat: 0.3, cholesterol: 550,
            sodium: 1480, fibre: 5, sugars: 10, potassium: 1280, calcium: 140, iron: 5))

        let eggs = try await item("2 Eggs with Potatoes (without toast)", searching: "cora 2 eggs potatoes")
        XCTAssertEqual(core(eggs.perServing), Nutrients(kcal: 490, protein: 15, fat: 33, carbs: 35))
    }

    func testWhiteSpotLeavesContradictingValuesEmpty() async throws {
        let burger = try await item("The Legendary Burger", searching: "white spot legendary burger")
        XCTAssertEqual(burger.restaurant, "White Spot")
        XCTAssertEqual(burger.servingGrams, 238)
        XCTAssertEqual(core(burger.perServing), Nutrients(kcal: 781, protein: 29, fat: 49, carbs: 53))
        XCTAssertEqual(burger.sodiumMg, 850)
        XCTAssertEqual(burger.calciumDV, 8)
        XCTAssertEqual(burger.ironDV, 32)

        // The guide's tables disagree about its calcium and iron.
        let prawns = try await item("Garlic Prawns", searching: "white spot garlic prawns")
        XCTAssertEqual(prawns.kcal, 220)
        XCTAssertNil(prawns.calciumDV)
        XCTAssertNil(prawns.ironDV)
        XCTAssertNotNil(prawns.note)
    }

    func testBeaverTailsKeepsNutrientsThePageOmitsEmpty() async throws {
        let classic = try await item("The Classic Pastry", searching: "beavertails classic")
        XCTAssertEqual(classic.restaurant, "BeaverTails")
        XCTAssertEqual(classic.allergens, "Gluten, Soy, Dairy")
        XCTAssertEqual(classic.perServing, Nutrients(
            kcal: 380, protein: 7, fat: 17, carbs: 53, saturatedFat: 3, cholesterol: 5, sodium: 380,
            fibre: 3, sugars: 18))
        XCTAssertNil(classic.transFat)

        let coffee = try await item("Coffee", searching: "beavertails coffee")
        XCTAssertEqual(coffee.kcal, 6)
        XCTAssertNil(coffee.fat)
    }

    func testBostonPizzaNamesSayTheSizeAndVersion() async throws {
        let slice = try await item(
            "Pepperoni Pizza, medium (1 slice)", searching: "boston pizza pepperoni medium")
        XCTAssertEqual(slice.restaurant, "Boston Pizza")
        XCTAssertEqual(core(slice.perServing), Nutrients(kcal: 200, protein: 10, fat: 7, carbs: 24))
        XCTAssertEqual(slice.saturatedFat, 3.5)
        XCTAssertEqual(slice.sodiumMg, 410)
        XCTAssertEqual(slice.calciumDV, 10)
        XCTAssertEqual(slice.ironDV, 15)

        // The page lists four kinds without saying which is which.
        let tacos = try await restaurants.search("boston pizza tacos")
        XCTAssertEqual(Set(tacos.map(\.kcal)), [740, 760, 870, 890], "\(tacos.map(\.name))")
        XCTAssertTrue(tacos.allSatisfy { $0.note != nil })
    }

    func testAWIsTheCanadianMenuAndLeavesMisprintsOut() async throws {
        // The US company's menu has no Teen Burger.
        let teen = try await item("Teen Burger™", searching: "a&w teen burger")
        XCTAssertEqual(teen.restaurant, "A&W")
        XCTAssertEqual(teen.servingGrams, 250)
        XCTAssertEqual(core(teen.perServing), Nutrients(kcal: 500, protein: 27, fat: 30, carbs: 36))
        XCTAssertEqual(teen.sodiumMg, 910)
        XCTAssertEqual(teen.calciumDV, 10)
        XCTAssertEqual(teen.ironDV, 25)

        // The site prints more fat than with cheese.
        let grandpa = try await item("Grandpa Burger™", searching: "aw grandpa burger")
        XCTAssertEqual(grandpa.kcal, 760)
        XCTAssertNil(grandpa.fat)
        XCTAssertNotNil(grandpa.note)

        // The site prints its mL as grams.
        let latte = try await item("Latte (Large, Oat Beverage, 535 mL)", searching: "a&w latte large oat")
        XCTAssertEqual(latte.kcal, 220)
        XCTAssertNil(latte.servingGrams)
    }

    func testJackAstorsNamesSayTheServingAndKeepCaloriesOnlyItemsEmpty() async throws {
        let nachos = try await item(
            "Loaded Beef Nachos (1 of 2 servings)", searching: "jack astors loaded beef nachos")
        XCTAssertEqual(nachos.restaurant, "Jack Astor's")
        XCTAssertEqual(core(nachos.perServing), Nutrients(kcal: 1427, protein: 48, fat: 77, carbs: 122))

        // The page prints more protein than the calories allow.
        let burger = try await item("Cheeseburger", searching: "jack astors cheeseburger")
        XCTAssertEqual(burger.kcal, 1030)
        XCTAssertNil(burger.protein)
        XCTAssertNotNil(burger.note)

        // The page prints the values for one gram.
        let fingers = try await item(
            "Sauced & Tossed Chicken Fingers", searching: "jack astors sauced tossed chicken fingers")
        XCTAssertEqual(fingers.servingGrams, 478)
        XCTAssertEqual(fingers.kcal, 956)

        let sprite = try await item("Sprite", searching: "jack astors sprite")
        XCTAssertEqual(sprite.kcal, 140)
        XCTAssertNil(sprite.carbs)
    }

    func testLoneStarHasThe2026Guide() async throws {
        // 330 kcal in the 2025 guide.
        let burger = try await item("Big Smash Burger (with side)", searching: "lone star big smash burger")
        XCTAssertEqual(burger.restaurant, "Lone Star Texas Grill")
        XCTAssertEqual(burger.kcal, 960)
        XCTAssertNotNil(burger.note)

        let salad = try await item("Taco Beef Salad", searching: "lone star taco beef salad")
        XCTAssertEqual(salad.servingGrams, 673)
        XCTAssertEqual(salad.perServing, Nutrients(
            kcal: 1060, protein: 43, fat: 51, carbs: 97, saturatedFat: 21, transFat: 2, cholesterol: 125,
            sodium: 2210, fibre: 11, sugars: 9))

        // The guide prints less saturated fat than for 4 pieces.
        let churros = try await item("Churros (8 pieces)", searching: "lone star churros 8")
        XCTAssertEqual(churros.kcal, 860)
        XCTAssertNil(churros.saturatedFat)
    }

    func testSwissChaletDinnersSayWhatTheyInclude() async throws {
        let dinner = try await item(
            "Quarter Chicken Dinner - White Meat", searching: "swiss chalet quarter chicken dinner white")
        XCTAssertEqual(dinner.restaurant, "Swiss Chalet")
        XCTAssertEqual(dinner.servingGrams, 388)
        XCTAssertEqual(dinner.allergens, "Milk, Wheat")
        XCTAssertNotNil(dinner.note)
        XCTAssertEqual(dinner.perServing, Nutrients(
            kcal: 540, protein: 63, fat: 19, carbs: 32, saturatedFat: 7, transFat: 0.2, cholesterol: 185,
            sodium: 1450, fibre: 2, sugars: 2, potassium: 900, calcium: 30, iron: 2))
    }

    func testWendysIsTheCanadianMenu() async throws {
        // 560 kcal in the US.
        let sandwich = try await item("Spicy Chicken Sandwich", searching: "wendys spicy chicken sandwich")
        XCTAssertEqual(sandwich.restaurant, "Wendy's")
        XCTAssertEqual(core(sandwich.perServing), Nutrients(kcal: 450, protein: 24, fat: 20, carbs: 45))
        XCTAssertEqual(sandwich.sodiumMg, 1110)

        // The menu has a second copy with 650 kcal, too few for its beef.
        let baconators = try await restaurants.search("wendys baconator")
        XCTAssertEqual(baconators.filter { $0.name == "Baconator®" }.map(\.kcal), [900])
    }

    func testSecondCupKeepsMilksAndSizesApart() async throws {
        let latte = try await item(
            "Caffè Latte with Skim Milk (16 oz)", searching: "second cup caffe latte skim 16")
        XCTAssertEqual(latte.restaurant, "Second Cup")
        XCTAssertNil(latte.servingGrams)
        XCTAssertEqual(core(latte.perServing), Nutrients(kcal: 110, protein: 10, fat: 0, carbs: 16))
        XCTAssertEqual(latte.calciumDV, 35)

        // The guide's lines put it under Caffè Latte.
        let flatWhite = try await item(
            "Flat White with Soy Milk (8 oz)", searching: "second cup flat white soy")
        XCTAssertEqual(flatWhite.kcal, 80)
        XCTAssertNotNil(flatWhite.note)
    }

    func testTeriyakiExperienceLeavesCholesterolOutWhenTheProteinChanges() async throws {
        let chicken = try await item(
            "Classic Chicken Teriyaki", searching: "teriyaki experience classic chicken teriyaki")
        XCTAssertEqual(chicken.restaurant, "Teriyaki Experience")
        XCTAssertEqual(chicken.perServing, Nutrients(
            kcal: 640, protein: 41, fat: 6, carbs: 109, saturatedFat: 1, transFat: 0, cholesterol: 35,
            sodium: 2410, fibre: 6, sugars: 29))

        let tofu = try await item(
            "Hot Spicy Chicken, Tofu instead of Chicken", searching: "teriyaki experience hot spicy tofu")
        XCTAssertEqual(tofu.kcal, 630)
        XCTAssertNil(tofu.cholesterolMg)
        XCTAssertNotNil(tofu.note)
    }

    func testStarbucksKeepsSizesApart() async throws {
        let lattes = try await restaurants.search("starbucks caffe latte grande")
        let latte = try XCTUnwrap(lattes.first { $0.name == "Caffè Latte - Grande (473 mL)" },
                                  "\(lattes.map(\.name))")
        XCTAssertEqual(latte.restaurant, "Starbucks")
        XCTAssertEqual(latte.category, "Hot Coffee & Espresso")
        XCTAssertNil(latte.servingGrams)
        XCTAssertEqual(latte.perServing, Nutrients(
            kcal: 190, protein: 12, fat: 7, carbs: 19, saturatedFat: 4.5, transFat: 0.3, cholesterol: 30,
            sodium: 170, fibre: 0, sugars: 17))
        XCTAssertEqual(latte.note, "Made the default way, with 2% milk.")
        let iced = try XCTUnwrap(lattes.first { $0.name == "Iced Caffè Latte - Grande (473 mL)" })
        XCTAssertEqual(iced.kcal, 130)

        let croissants = try await restaurants.search("starbucks butter croissant")
        XCTAssertEqual(croissants.map(\.name), ["Butter Croissant"])
        XCTAssertEqual(croissants.first?.servingGrams, 62)
        XCTAssertEqual(croissants.first?.kcal, 260)

        // The carrier holds twelve cups, and the values are for one.
        let travellers = try await restaurants.search("starbucks coffee traveller")
        XCTAssertEqual(travellers.count, 4)
        XCTAssertTrue(travellers.allSatisfy { $0.name.hasSuffix("(one 236 mL cup)") }, "\(travellers.map(\.name))")

        // The site's weight is less than the cookie's fat, carbs and protein.
        let cookies = try await restaurants.search("starbucks ginger molasses cookie")
        XCTAssertEqual(cookies.first?.kcal, 350)
        XCTAssertNil(cookies.first?.servingGrams)
        XCTAssertNotNil(cookies.first?.note)

        // Coffee beans have no nutrition values.
        let beans = try await restaurants.search("starbucks sumatra")
        XCTAssertTrue(beans.isEmpty, "\(beans.map(\.name))")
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
