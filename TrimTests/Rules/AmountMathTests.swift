import XCTest
@testable import Trim

final class AmountMathTests: XCTestCase {
    private let cup = PortionValue(label: "1 cup", amount: 240)
    private let apple = PortionValue(label: "1 medium", amount: 182)

    func testFactorForEachUnit() {
        XCTAssertEqual(AmountMath.factor(unit: .base, quantity: 150, basis: .g), 1.5, accuracy: 1e-9)
        XCTAssertEqual(AmountMath.factor(unit: .base, quantity: 355, basis: .ml), 3.55, accuracy: 1e-9)
        XCTAssertEqual(
            AmountMath.factor(unit: .portion(label: "1 medium", amount: 182), quantity: 2, basis: .g),
            3.64, accuracy: 1e-9)
        XCTAssertEqual(AmountMath.factor(unit: .serving, quantity: 1.5, basis: .serving), 1.5, accuracy: 1e-9)
    }

    func testPerServingAndPer100RoundTrip() {
        let label = Nutrients(kcal: 140, protein: 3, fat: nil, carbs: 22)
        let per100 = AmountMath.per100(fromPerServing: label, servingAmount: 28)
        XCTAssertEqual(per100.kcal, 500, accuracy: 1e-9)
        XCTAssertEqual(per100.protein!, 10.714285714, accuracy: 1e-6)
        XCTAssertNil(per100.fat)

        let back = AmountMath.perServing(fromPer100: per100, servingAmount: 28)
        XCTAssertEqual(back.kcal, 140, accuracy: 1e-9)
        XCTAssertEqual(back.protein!, 3, accuracy: 1e-9)
        XCTAssertNil(back.fat)
        XCTAssertEqual(back.carbs!, 22, accuracy: 1e-9)
    }

    func testAvailableUnitsForEachBasis() {
        XCTAssertEqual(
            AmountMath.availableUnits(basis: .g, portions: [apple, cup]),
            [.base, .portion(label: "1 medium", amount: 182), .portion(label: "1 cup", amount: 240)])
        XCTAssertEqual(AmountMath.availableUnits(basis: .ml, portions: []), [.base])
        XCTAssertEqual(AmountMath.availableUnits(basis: .serving, portions: []), [.serving])
    }

    func testPrefillUsesLastUseWhenStillAvailable() {
        let lastUse = (quantity: 2.0, unit: AmountUnit.portion(label: "1 cup", amount: 240))
        let result = AmountMath.prefill(lastUse: lastUse, basis: .g, portions: [apple, cup])
        XCTAssertEqual(result.quantity, 2)
        XCTAssertEqual(result.unit, .portion(label: "1 cup", amount: 240))
    }

    func testPrefillServingOnFoodNowPer100FallsBackToFirstPortion() {
        let lastUse = (quantity: 1.0, unit: AmountUnit.serving)
        let result = AmountMath.prefill(lastUse: lastUse, basis: .g, portions: [apple, cup])
        XCTAssertEqual(result.quantity, 1)
        XCTAssertEqual(result.unit, .portion(label: "1 medium", amount: 182))
    }

    func testPrefillRemovedPortionFallsBackToFirstPortion() {
        let lastUse = (quantity: 3.0, unit: AmountUnit.portion(label: "1 slice", amount: 30))
        let result = AmountMath.prefill(lastUse: lastUse, basis: .g, portions: [apple])
        XCTAssertEqual(result.quantity, 1)
        XCTAssertEqual(result.unit, .portion(label: "1 medium", amount: 182))
    }

    func testPrefillWithoutPortionsOrLastUse() {
        let per100 = AmountMath.prefill(lastUse: nil, basis: .g, portions: [])
        XCTAssertEqual(per100.quantity, 100)
        XCTAssertEqual(per100.unit, .base)

        let perServing = AmountMath.prefill(lastUse: nil, basis: .serving, portions: [])
        XCTAssertEqual(perServing.quantity, 1)
        XCTAssertEqual(perServing.unit, .serving)
    }

    func testNutrientsScaledKeepsUnknown() {
        let scaled = Nutrients(kcal: 100, protein: nil, fat: 2, carbs: nil).scaled(by: 1.5)
        XCTAssertEqual(scaled, Nutrients(kcal: 150, protein: nil, fat: 3, carbs: nil))
    }

    // MARK: resolve

    func testResolveBaseAndServingNeedTheSameBasis() {
        XCTAssertEqual(AmountMath.resolve(unit: .base, itemBasis: .g, foodBasis: .g, portions: []), .base)
        XCTAssertNil(AmountMath.resolve(unit: .base, itemBasis: .g, foodBasis: .ml, portions: []))
        XCTAssertEqual(AmountMath.resolve(unit: .serving, itemBasis: .serving, foodBasis: .serving, portions: []), .serving)
        XCTAssertNil(AmountMath.resolve(unit: .serving, itemBasis: .serving, foodBasis: .g, portions: []))
    }

    func testResolvePortionByLabelWithCurrentAmount() {
        let stored = AmountUnit.portion(label: "1 medium", amount: 150)
        XCTAssertEqual(
            AmountMath.resolve(unit: stored, itemBasis: .g, foodBasis: .g, portions: [cup, apple]),
            .portion(label: "1 medium", amount: 182))
        XCTAssertNil(AmountMath.resolve(unit: stored, itemBasis: .g, foodBasis: .g, portions: [cup]))
        XCTAssertNil(AmountMath.resolve(unit: stored, itemBasis: .g, foodBasis: .ml, portions: [apple]))
    }

    func testResolveDuplicateLabelUsesTheFirstPortion() {
        let portions = [PortionValue(label: "1 scoop", amount: 30), PortionValue(label: "1 scoop", amount: 45)]
        XCTAssertEqual(
            AmountMath.resolve(
                unit: .portion(label: "1 scoop", amount: 45), itemBasis: .g, foodBasis: .g, portions: portions),
            .portion(label: "1 scoop", amount: 30))
    }
}
