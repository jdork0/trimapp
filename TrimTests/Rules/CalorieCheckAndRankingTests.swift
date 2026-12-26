import XCTest
@testable import Trim

final class CalorieCheckAndRankingTests: XCTestCase {
    // MARK: CalorieCheck

    func testNineteenPercentPassesAndTwentyOneWarns() {
        // 4 × 20.25 = 81 kcal from the macros: 19% under the stated 100.
        XCTAssertNil(CalorieCheck.warning(for: Nutrients(kcal: 100, protein: 0, fat: 0, carbs: 20.25)))
        // 4 × 19.75 = 79 kcal: 21% under.
        XCTAssertEqual(
            CalorieCheck.warning(for: Nutrients(kcal: 100, protein: 0, fat: 0, carbs: 19.75)),
            .mismatch(stated: 100, computed: 79))
        // 9 × 13.5 = 121.5 kcal: 21.5% over.
        XCTAssertNotNil(CalorieCheck.warning(for: Nutrients(kcal: 100, protein: 0, fat: 13.5, carbs: 0)))
    }

    func testUnknownMacroOrZeroKcalGivesNoWarning() {
        XCTAssertNil(CalorieCheck.warning(for: Nutrients(kcal: 100, protein: nil, fat: 0, carbs: 0)))
        XCTAssertNil(CalorieCheck.warning(for: Nutrients(kcal: 0, protein: 10, fat: 10, carbs: 10)))
    }

    // MARK: Saved foods

    private func use(_ name: String, id: Int64, lastUsed: LocalDate?, count: Int, cnfID: Int? = nil) -> SavedFoodUse {
        SavedFoodUse(
            food: Food(
                id: id, name: name, source: cnfID == nil ? .manual : .cnf, cnfId: cnfID, basis: .g, kcal: 100,
                createdAt: 0, updatedAt: 0),
            lastUsed: lastUsed, useCount: count)
    }

    func testSortSaved() {
        let monday = LocalDate(year: 2026, month: 12, day: 7)
        let tuesday = LocalDate(year: 2026, month: 12, day: 8)
        let foods = [
            use("Never", id: 1, lastUsed: nil, count: 0),
            use("Monday often", id: 2, lastUsed: monday, count: 9),
            use("Tuesday once", id: 3, lastUsed: tuesday, count: 1),
            use("Tuesday twice", id: 4, lastUsed: tuesday, count: 2),
        ]
        XCTAssertEqual(
            FoodRanking.sortSaved(foods).map(\.food.name),
            ["Tuesday twice", "Tuesday once", "Monday often", "Never"])
    }

    func testMergeMovesSavedCNFFoodIntoSavedGroup() {
        let egg = use("Egg", id: 1, lastUsed: nil, count: 3, cnfID: 123)
        let boiled = CNFFood(id: 123, name: "Egg, whole, boiled", per100g: Nutrients(kcal: 155))
        let raw = CNFFood(id: 124, name: "Egg, whole, raw", per100g: Nutrients(kcal: 143))
        // "Egg" doesn't match "boiled egg" by name, so the saved group starts empty.
        XCTAssertFalse(FoodRanking.matches(name: "Egg", brand: nil, query: "boiled egg"))
        let groups = FoodRanking.merge(saved: [], cnf: [boiled, raw], savedByCNFID: [123: egg])
        XCTAssertEqual(groups.saved.map(\.food.name), ["Egg"])
        XCTAssertEqual(groups.cnf.map(\.id), [124])
    }

    func testMergeDoesNotListASavedFoodTwice() {
        let egg = use("Egg", id: 1, lastUsed: nil, count: 3, cnfID: 123)
        let boiled = CNFFood(id: 123, name: "Egg, whole, boiled", per100g: Nutrients(kcal: 155))
        let groups = FoodRanking.merge(saved: [egg], cnf: [boiled], savedByCNFID: [123: egg])
        XCTAssertEqual(groups.saved.count, 1)
        XCTAssertTrue(groups.cnf.isEmpty)
    }

    func testMatchesAnyWordOrderAndIgnoresCaseAndAccents() {
        XCTAssertTrue(FoodRanking.matches(name: "Yogurt, Greek", brand: nil, query: "greek yogurt"))
        XCTAssertTrue(FoodRanking.matches(name: "Crème fraîche", brand: nil, query: "creme"))
        XCTAssertTrue(FoodRanking.matches(name: "Peanut butter", brand: "Kraft", query: "kraft peanut"))
        XCTAssertFalse(FoodRanking.matches(name: "Peanut butter", brand: nil, query: "almond butter"))
        XCTAssertTrue(FoodRanking.matches(name: "Anything", brand: nil, query: "  "))
    }

    // MARK: CNF ranking

    private func cnf(_ id: Int, _ name: String, alias: Bool = false) -> CNFFood {
        CNFFood(id: id, name: name, per100g: Nutrients(kcal: 100), viaAlias: alias)
    }

    func testEggRanksRawEggFirst() {
        let results = [cnf(1, "Egg, whole, fried"), cnf(2, "Eggplant, raw"), cnf(3, "Egg, whole, raw")]
        XCTAssertEqual(
            FoodRanking.rankCNF(results: results, query: "egg").map(\.name),
            ["Egg, whole, raw", "Egg, whole, fried", "Eggplant, raw"])
    }

    func testAliasHitRanksFirst() {
        let results = [cnf(1, "Milk, chocolate"), cnf(2, "Beverage, dairy, partly skimmed, 2% M.F.", alias: true)]
        XCTAssertEqual(FoodRanking.rankCNF(results: results, query: "milk").first?.id, 2)
    }

    func testRawIsMatchedAsAWholeWord() {
        // If "straw" counted as "raw", both would share every key and the
        // shorter name would come first.
        let results = [cnf(1, "Strawberries, frozen"), cnf(2, "Plums, raw, ripe skin")]
        XCTAssertEqual(FoodRanking.rankCNF(results: results, query: "zzz").map(\.id), [2, 1])
    }

    func testEqualKeysKeepInputOrder() {
        let results = [cnf(1, "Pear, raw"), cnf(2, "Plum, raw")]
        XCTAssertEqual(FoodRanking.rankCNF(results: results, query: "zzz").map(\.id), [1, 2])
        XCTAssertEqual(FoodRanking.rankCNF(results: results.reversed(), query: "zzz").map(\.id), [2, 1])
    }

    func testRankingIgnoresAccents() {
        let results = [cnf(1, "Cheese, cream"), cnf(2, "Crème fraîche")]
        XCTAssertEqual(FoodRanking.rankCNF(results: results, query: "creme").first?.id, 2)
    }

    func testSuggestedShortName() {
        XCTAssertEqual(FoodRanking.suggestedShortName(cnfName: "Apple, raw, with skin"), "Apple")
        XCTAssertEqual(FoodRanking.suggestedShortName(cnfName: "Oatmeal"), "Oatmeal")
    }
}
