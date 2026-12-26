import XCTest
@testable import Trim

final class RecipeMathTests: XCTestCase {
    private let beans = Nutrients(kcal: 900, protein: 60, fat: 4, carbs: 160)
    private let oil = Nutrients(kcal: 100, protein: 0, fat: 11, carbs: 0)

    func testDividesTheSumByTheServings() throws {
        let four = RecipeMath.perServing(ingredients: [beans, oil], servings: 4)
        XCTAssertEqual(four, Nutrients(kcal: 250, protein: 15, fat: 3.75, carbs: 40))

        let some = RecipeMath.perServing(ingredients: [beans, oil], servings: 2.5)
        XCTAssertEqual(some.kcal, 400, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(some.protein), 24, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(some.fat), 6, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(some.carbs), 64, accuracy: 1e-9)
    }

    /// Unknown counts as 0 (TODO item 5), whichever ingredient has the gap.
    func testAnUnknownMacroAddsZero() {
        var unknownFat = beans
        unknownFat.fat = nil
        for ingredients in [[unknownFat, oil], [oil, unknownFat]] {
            let values = RecipeMath.perServing(ingredients: ingredients, servings: 4)
            XCTAssertEqual(values, Nutrients(kcal: 250, protein: 15, fat: 2.75, carbs: 40))
        }
    }

    func testAValueIsUnknownOnlyWhenNoIngredientHasIt() {
        var salted = beans
        salted.sodium = 800
        salted.fibre = nil
        var noFat = oil
        noFat.fat = nil
        var noFatBeans = beans
        noFatBeans.fat = nil
        let values = RecipeMath.perServing(ingredients: [salted, oil], servings: 4)
        XCTAssertEqual(values.sodium, 200)
        XCTAssertNil(values.fibre)
        XCTAssertNil(values.iron)
        XCTAssertNil(RecipeMath.perServing(ingredients: [noFatBeans, noFat], servings: 2).fat)
    }
}
