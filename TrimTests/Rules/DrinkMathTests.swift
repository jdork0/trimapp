import XCTest
@testable import Trim

final class DrinkMathTests: XCTestCase {
    private func subtype(_ type: DrinkType, _ code: String) throws -> DrinkSubtype {
        try XCTUnwrap(DrinkSubtype.find(type: type, code: code))
    }

    /// Canada's guidance gives these three as one standard drink each.
    func testCanadianExamplesAreOneStandardDrink() {
        XCTAssertEqual(DrinkMath.standardDrinks(abv: 5, volume: 341, count: 1), 1, accuracy: 0.02)
        XCTAssertEqual(DrinkMath.standardDrinks(abv: 12, volume: 142, count: 1), 1, accuracy: 0.02)
        XCTAssertEqual(DrinkMath.standardDrinks(abv: 40, volume: 43, count: 1), 1, accuracy: 0.02)
    }

    func testRegularBeerIsEthanolPlusCarbs() throws {
        let estimate = DrinkMath.estimate(subtype: try subtype(.beer, "regular"), abv: 5, volume: 341, count: 1)
        let ethanolGrams = 341 * 0.05 * 0.789
        let carbs = 3.41 * 3.6
        XCTAssertEqual(estimate.carbs, carbs, accuracy: 1e-9)
        XCTAssertEqual(estimate.kcal, ethanolGrams * 7 + carbs * 4, accuracy: 1e-9)
        XCTAssertEqual(estimate.kcal, 143.3, accuracy: 0.05)
    }

    /// CNF's own strong beer value (0.27 g per 100 mL) is below light beer's.
    func testStrongBeerHasMoreCarbsThanRegularAndLight() throws {
        let strong = try subtype(.beer, "strong").carbsPer100mL
        let regular = try subtype(.beer, "regular").carbsPer100mL
        XCTAssertGreaterThan(strong, regular)
        XCTAssertGreaterThan(regular, try subtype(.beer, "light").carbsPer100mL)
    }

    func testCountMultipliesEverything() throws {
        let regular = try subtype(.beer, "regular")
        let one = DrinkMath.estimate(subtype: regular, abv: 5, volume: 341, count: 1)
        let two = DrinkMath.estimate(subtype: regular, abv: 5, volume: 341, count: 2)
        XCTAssertEqual(two.kcal, one.kcal * 2, accuracy: 1e-9)
        XCTAssertEqual(two.carbs, one.carbs * 2, accuracy: 1e-9)
        XCTAssertEqual(
            DrinkMath.standardDrinks(abv: 5, volume: 341, count: 2),
            DrinkMath.standardDrinks(abv: 5, volume: 341, count: 1) * 2, accuracy: 1e-9)
    }

    func testStraightSpiritHasNoCarbs() throws {
        let estimate = DrinkMath.estimate(subtype: try subtype(.spirit, "straight"), abv: 40, volume: 43, count: 1)
        XCTAssertEqual(estimate.carbs, 0)
        XCTAssertEqual(estimate.kcal, 43 * 0.4 * 0.789 * 7, accuracy: 1e-9)
    }

    func testZeroABVGivesNoStandardDrinksAndCarbCaloriesOnly() throws {
        let estimate = DrinkMath.estimate(subtype: try subtype(.beer, "non_alcoholic"), abv: 0, volume: 341, count: 1)
        XCTAssertEqual(DrinkMath.standardDrinks(abv: 0, volume: 341, count: 1), 0)
        XCTAssertEqual(estimate.kcal, estimate.carbs * 4, accuracy: 1e-9)
    }

    /// About 21 kcal per 1% in a can. Labels: about 100 kcal at 5%, and 160
    /// to 180 at 8%.
    func testSeltzerIsCloseToLabels() throws {
        let seltzer = try subtype(.seltzer, "hard_seltzer")
        let volume = try XCTUnwrap(DrinkType.seltzer.defaultVolume)
        XCTAssertEqual(volume, 355)
        XCTAssertEqual(seltzer.defaultABV, 5)
        let regular = DrinkMath.estimate(subtype: seltzer, abv: 5, volume: volume, count: 1)
        XCTAssertEqual(regular.kcal, 106.55, accuracy: 0.01)
        XCTAssertEqual(regular.carbs, 2.13, accuracy: 1e-9)
        XCTAssertEqual(regular.kcal, 100, accuracy: 10)
        let strong = DrinkMath.estimate(subtype: seltzer, abv: 8, volume: volume, count: 1)
        XCTAssertEqual(strong.kcal, 165.37, accuracy: 0.01)
        XCTAssertTrue((160...180).contains(strong.kcal))
    }

    func testCustomKeepsTheTypedCaloriesAndCountsTheRestAsCarbs() {
        let ethanolKcal = 355 * 0.05 * 0.789 * 7
        let one = DrinkMath.customEstimate(kcalPerDrink: 150, abv: 5, volume: 355, count: 1)
        XCTAssertEqual(one.kcal, 150)
        XCTAssertEqual(one.carbs, (150 - ethanolKcal) / 4, accuracy: 1e-9)
        let three = DrinkMath.customEstimate(kcalPerDrink: 150, abv: 5, volume: 355, count: 3)
        XCTAssertEqual(three.kcal, 450)
        XCTAssertEqual(three.carbs, one.carbs * 3, accuracy: 1e-9)
    }

    /// A label may round down to less than the alcohol alone supplies.
    func testCustomCarbsAreNeverBelowZero() {
        let estimate = DrinkMath.customEstimate(kcalPerDrink: 90, abv: 5, volume: 355, count: 2)
        XCTAssertEqual(estimate.kcal, 180)
        XCTAssertEqual(estimate.carbs, 0)
    }

    func testOnlyCustomStartsWithoutAVolumeAndABV() {
        for type in DrinkType.allCases {
            XCTAssertEqual(type.defaultVolume == nil, type == .custom, type.rawValue)
            for subtype in type.subtypes {
                XCTAssertEqual(subtype.defaultABV == nil, type == .custom, subtype.id)
            }
        }
    }

    func testEveryTypeHasSubtypesWithUniqueCodes() {
        for type in DrinkType.allCases {
            let codes = type.subtypes.map(\.code)
            XCTAssertFalse(codes.isEmpty, type.rawValue)
            XCTAssertEqual(Set(codes).count, codes.count, type.rawValue)
        }
        XCTAssertNil(DrinkSubtype.find(type: .wine, code: "liqueur"), "a code belongs to one type")
    }

    func testCiderAndCoolerAreSeparateMenuEntries() {
        XCTAssertEqual(
            DrinkMenuItem.all.map(\.title),
            ["Beer", "Wine", "Spirit", "Cider", "Cooler", "Seltzer", "Custom"])
        XCTAssertEqual(DrinkMenuItem.all.flatMap(\.subtypes), DrinkSubtype.all, "every kind is offered once")
        for item in DrinkMenuItem.all {
            for subtype in item.subtypes {
                XCTAssertEqual(DrinkMenuItem.containing(type: subtype.type, code: subtype.code), item, subtype.id)
            }
        }
        XCTAssertEqual(DrinkMenuItem.containing(type: .cider, code: "from_the_future").title, "Cider")
    }
}
