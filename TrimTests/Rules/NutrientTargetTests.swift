import XCTest
@testable import Trim

/// The expected amounts are typed from Health Canada's tables, apart from the
/// ones in `NutrientTarget`.
final class NutrientTargetTests: XCTestCase {
    private let order: [NutrientField] = [
        .fibre, .sodium, .potassium, .calcium, .iron, .vitaminA, .vitaminD, .vitaminC, .folate, .vitaminB12,
    ]

    private func amounts(_ sex: Sex, _ age: Int) -> [Double?] {
        order.map { NutrientTarget.adult($0, sex: sex, age: age)?.amount }
    }

    func testEveryAmountAtBothEndsOfEachAgeBand() {
        for age in [19, 50] {
            XCTAssertEqual(amounts(.male, age), [38, 2300, 3400, 1000, 8, 900, 15, 90, 400, 2.4], "male \(age)")
            XCTAssertEqual(amounts(.female, age), [25, 2300, 2600, 1000, 18, 700, 15, 75, 400, 2.4], "female \(age)")
        }
        for age in [51, 70] {
            XCTAssertEqual(amounts(.male, age), [30, 2300, 3400, 1000, 8, 900, 15, 90, 400, 2.4], "male \(age)")
            XCTAssertEqual(amounts(.female, age), [21, 2300, 2600, 1200, 8, 700, 15, 75, 400, 2.4], "female \(age)")
        }
        for age in [71, 100] {
            XCTAssertEqual(amounts(.male, age), [30, 2300, 3400, 1200, 8, 900, 20, 90, 400, 2.4], "male \(age)")
            XCTAssertEqual(amounts(.female, age), [21, 2300, 2600, 1200, 8, 700, 20, 75, 400, 2.4], "female \(age)")
        }
    }

    func testOnlySodiumIsALimitAndFourNutrientsHaveNoTarget() {
        let targets = NutrientField.allCases.map { ($0, NutrientTarget.adult($0, sex: .female, age: 40)) }
        XCTAssertEqual(targets.filter { $0.1?.isLimit == true }.map(\.0), [.sodium])
        XCTAssertEqual(targets.filter { $0.1 == nil }.map(\.0), [.saturatedFat, .transFat, .sugars, .cholesterol])
    }

    func testSettingsGiveTargetsOnlyWithEverythingNeeded() {
        var settings = AppSettings.defaults
        settings.nutrientsEnabled = true
        settings.nutrientTargetsEnabled = true
        settings.sex = .female
        settings.birthYear = 1976
        XCTAssertEqual(settings.nutrientTargets(inYear: 2026)[.iron]?.amount, 18, "50")
        XCTAssertEqual(settings.nutrientTargets(inYear: 2027)[.iron]?.amount, 8, "51")
        XCTAssertEqual(settings.nutrientTargets(inYear: 2026).count, 10)
        XCTAssertEqual(settings.nutrientTargets(inYear: 1994), [:], "18")
        XCTAssertEqual(settings.nutrientTargets(inYear: 1995).count, 10, "19")

        let changes: [(inout AppSettings) -> Void] = [
            { $0.nutrientsEnabled = false }, { $0.nutrientTargetsEnabled = false },
            { $0.sex = nil }, { $0.birthYear = nil },
        ]
        for change in changes {
            var changed = settings
            change(&changed)
            XCTAssertEqual(changed.nutrientTargets(inYear: 2026), [:])
        }
    }
}
