import XCTest
@testable import Trim

/// One test per product fixture; see `OFFFixtures` for which are real and
/// which are hand-edited.
final class OFFMapperTests: XCTestCase {
    private let barcode = "0068100084245"

    private func draft(_ fixture: String) throws -> FoodDraft? {
        OFFMapper.draft(from: try OFFFixtures.product(fixture), barcode: barcode)
    }

    // MARK: Fixtures

    func testPer100g() throws {
        let draft = try XCTUnwrap(try draft("per100g"))
        XCTAssertEqual(draft.name, "Smooth Peanut Butter")
        XCTAssertEqual(draft.brand, "Kraft")
        XCTAssertEqual(draft.source, .off)
        XCTAssertEqual(draft.barcode, barcode)
        XCTAssertNil(draft.cnfID)
        XCTAssertEqual(draft.basis, .g)
        XCTAssertNil(draft.servingLabel)
        XCTAssertEqual(draft.per100OrServing.kcal, 600)
        XCTAssertEqual(draft.per100OrServing.protein, 20)
        XCTAssertEqual(try XCTUnwrap(draft.per100OrServing.fat), 53.333, accuracy: 0.001)
        XCTAssertEqual(draft.per100OrServing.carbs, 20)
        XCTAssertEqual(draft.portions, [PortionValue(label: "1 tbsp (15 g)", amount: 15)])
        XCTAssertEqual(draft.notes, [])
    }

    func testKJOnlyIsConverted() throws {
        let draft = try XCTUnwrap(try draft("kj_only"))
        XCTAssertEqual(draft.per100OrServing.kcal, 1778.75 / 4.184, accuracy: 0.0001)
        XCTAssertEqual(draft.notes, [.convertedFromKJ])
        XCTAssertEqual(draft.per100OrServing.protein, 12.5)
    }

    func testPerServingOnlyWithWeightIsConvertedToPer100() throws {
        let draft = try XCTUnwrap(try draft("per_serving_only"))
        XCTAssertEqual(draft.basis, .g)
        XCTAssertEqual(draft.notes, [.perServingDerived])
        XCTAssertEqual(draft.per100OrServing.kcal, 211 / 79 * 100, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(draft.per100OrServing.protein), 8 / 79 * 100, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(draft.per100OrServing.fat), 2.5 / 79 * 100, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(draft.per100OrServing.carbs), 35 / 79 * 100, accuracy: 0.0001)
        XCTAssertEqual(draft.portions, [PortionValue(label: "2 slices (79 g)", amount: 79)])
    }

    func testPer100mL() throws {
        let draft = try XCTUnwrap(try draft("per100ml"))
        XCTAssertEqual(draft.basis, .ml)
        XCTAssertEqual(draft.per100OrServing, Nutrients(kcal: 48, protein: 1.2, fat: 1.0, carbs: 8.4))
        XCTAssertEqual(draft.portions, [PortionValue(label: "1 cup (250 mL)", amount: 250)])
        XCTAssertEqual(draft.brand, "Brand A", "first of \"Brand A, Brand B\"")
    }

    func testNumbersAsTextAreParsedAndAnObjectIsNil() throws {
        let draft = try XCTUnwrap(try draft("numbers_as_text"))
        XCTAssertEqual(draft.per100OrServing.kcal, 400)
        XCTAssertEqual(draft.per100OrServing.protein, 12.5, "decimal comma")
        XCTAssertEqual(draft.per100OrServing.carbs, 75, "spaces around the number")
        XCTAssertNil(draft.per100OrServing.fat, "a JSON object decodes as nil")
        XCTAssertEqual(draft.portions.first?.amount, 40, "serving_quantity as text")
    }

    func testMissingMacrosStayNil() throws {
        let draft = try XCTUnwrap(try draft("missing_macros"))
        XCTAssertEqual(draft.per100OrServing.kcal, 400)
        XCTAssertEqual(draft.per100OrServing.protein, 12.5)
        XCTAssertNil(draft.per100OrServing.fat)
        XCTAssertNil(draft.per100OrServing.carbs)
    }

    func testNoEnergyGivesNoDraft() throws {
        XCTAssertNil(try draft("no_energy"))
    }

    func testEstimatedValuesAreNeverUsed() throws {
        let product = try OFFFixtures.product("estimated_only")
        XCTAssertNil(product.nutriment("energy-kcal_100g"))
        XCTAssertNil(OFFMapper.draft(from: product, barcode: barcode))
    }

    // MARK: Rules not covered by a fixture

    func testBasesAreNeverMixed() {
        let product = OFFProduct(nutriments: ["energy-kcal_100g": 250, "proteins_serving": 4, "fat_100g": 10])
        let draft = OFFMapper.draft(from: product, barcode: barcode)
        XCTAssertNil(draft?.per100OrServing.protein)
        XCTAssertEqual(draft?.per100OrServing.fat, 10)
    }

    func testPer100WithoutServingHasNoPortion() {
        let product = OFFProduct(productName: "Flour", nutriments: ["energy-kcal_100g": 364])
        let draft = OFFMapper.draft(from: product, barcode: barcode)
        XCTAssertEqual(draft?.basis, .g)
        XCTAssertEqual(draft?.portions, [])
    }

    func testPerServingWithoutWeightUsesServingBasis() {
        let product = OFFProduct(
            nutriments: ["energy-kcal_serving": 190, "proteins_serving": 10], servingSize: "1 bar")
        let draft = OFFMapper.draft(from: product, barcode: barcode)
        XCTAssertEqual(draft?.basis, .serving)
        XCTAssertEqual(draft?.servingLabel, "1 bar")
        XCTAssertEqual(draft?.per100OrServing, Nutrients(kcal: 190, protein: 10, fat: nil, carbs: nil))
        XCTAssertEqual(draft?.portions, [])
        XCTAssertEqual(draft?.notes, [])
    }

    func testEnergyInKJUnderThePlainKey() {
        let product = OFFProduct(nutriments: ["energy_100g": 418.4])
        let draft = OFFMapper.draft(from: product, barcode: barcode)
        XCTAssertEqual(try XCTUnwrap(draft?.per100OrServing.kcal), 100, accuracy: 0.0001)
        XCTAssertEqual(draft?.notes, [.convertedFromKJ])
    }

    func testMillilitresFromTheQuantityText() {
        for quantity in ["1.89 L", "355 ml", "33cl"] {
            let product = OFFProduct(nutriments: ["energy-kcal_100g": 42], quantity: quantity)
            XCTAssertEqual(OFFMapper.draft(from: product, barcode: barcode)?.basis, .ml, quantity)
        }
        let product = OFFProduct(nutriments: ["energy-kcal_100g": 42], quantity: "1 roll")
        XCTAssertEqual(OFFMapper.draft(from: product, barcode: barcode)?.basis, .g)
    }

    // MARK: Nutrition Facts nutrients

    /// Open Food Facts gives every value in g; the mg fields are × 1000.
    func testLabelNutrientsInAppUnits() throws {
        let values = try XCTUnwrap(try draft("per100g")).per100OrServing
        XCTAssertEqual(try XCTUnwrap(values.sodium), 433.333, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(values.fibre), 6.667, accuracy: 0.001)
        XCTAssertEqual(values.saturatedFat, 10)
        XCTAssertEqual(try XCTUnwrap(values.sugars), 6.667, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(values.potassium), 500, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(values.calcium), 66.667, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(values.iron), 2.667, accuracy: 0.001)
        // Not in the fixture.
        XCTAssertNil(values.transFat)
        XCTAssertNil(values.cholesterol)
    }

    func testPerServingLabelNutrientsAreScaledToPer100() throws {
        let draft = try XCTUnwrap(try draft("per_serving_only"))
        XCTAssertEqual(draft.notes, [.perServingDerived])
        let serving = try XCTUnwrap(draft.portions.first).amount
        let values = draft.per100OrServing
        XCTAssertEqual(try XCTUnwrap(values.sodium), 320 * 100 / serving, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(values.fibre), 3 * 100 / serving, accuracy: 0.001)
        XCTAssertEqual(values.transFat, 0)
    }

    /// µg fields are × 1,000,000 and vitamin C (mg) × 1000. Folate comes
    /// from `vitamin-b9`, else `folates`.
    func testVitaminsInAppUnits() throws {
        let product = OFFProduct(nutriments: [
            "energy-kcal_100g": 100, "vitamin-a_100g": 0.00009, "vitamin-d_100g": 0.0000025,
            "vitamin-c_100g": 0.0015, "folates_100g": 0.00004, "vitamin-b12_100g": 0.0000006,
        ])
        let values = try XCTUnwrap(OFFMapper.draft(from: product, barcode: barcode)).per100OrServing
        XCTAssertEqual(try XCTUnwrap(values.vitaminA), 90, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values.vitaminD), 2.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values.vitaminC), 1.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values.folate), 40, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(values.vitaminB12), 0.6, accuracy: 1e-9)

        let both = OFFProduct(nutriments: ["energy-kcal_100g": 100, "vitamin-b9_100g": 0.0001, "folates_100g": 0.00004])
        XCTAssertEqual(
            try XCTUnwrap(OFFMapper.draft(from: both, barcode: barcode)?.per100OrServing.folate), 100, accuracy: 1e-9)
    }

    func testNegativeLabelNutrientIsUnknown() {
        let product = OFFProduct(nutriments: ["energy-kcal_100g": 100, "sodium_100g": -0.1, "fiber_100g": 2])
        let values = OFFMapper.draft(from: product, barcode: barcode)?.per100OrServing
        XCTAssertNil(values?.sodium)
        XCTAssertEqual(values?.fibre, 2)
    }

    /// Monster Energy Zero Ultra (0070847015208) gives sodium 37000 g per
    /// 100 mL in the 2026-12-14 export. Above 100 g per 100 is unknown; the
    /// macros are kept as given.
    func testNutrientAboveOneHundredGramsPer100IsUnknown() {
        let product = OFFProduct(nutriments: [
            "energy-kcal_100g": 1, "carbohydrates_100g": 101, "sodium_100g": 37000, "fiber_100g": 100,
            "vitamin-c_100g": 0.012,
        ])
        let values = OFFMapper.draft(from: product, barcode: barcode)?.per100OrServing
        XCTAssertNil(values?.sodium)
        XCTAssertEqual(values?.fibre, 100)
        XCTAssertEqual(try XCTUnwrap(values?.vitaminC), 12, accuracy: 1e-9)
        XCTAssertEqual(values?.carbs, 101)

        // Per serving, the check is made after scaling: 60 g sugars in a
        // 50 g serving is 120 g per 100 g.
        let serving = OFFProduct(
            nutriments: ["energy-kcal_serving": 200, "sugars_serving": 60, "sodium_serving": 0.2],
            servingQuantity: 50)
        let scaled = OFFMapper.draft(from: serving, barcode: barcode)?.per100OrServing
        XCTAssertNil(scaled?.sugars)
        XCTAssertEqual(try XCTUnwrap(scaled?.sodium), 400, accuracy: 1e-9)
    }

    // MARK: Refresh

    func testRefreshedKeepsNameBrandAndBarcode() throws {
        let saved = FoodDraft(
            name: "PB", brand: "My brand", source: .manual, barcode: barcode, cnfID: nil,
            basis: .serving, servingLabel: "1 tbsp", per100OrServing: Nutrients(kcal: 90, protein: nil, fat: nil, carbs: nil))
        let fresh = try XCTUnwrap(try draft("per100g"))
        let refreshed = saved.refreshed(with: fresh)
        XCTAssertEqual(refreshed.name, "PB")
        XCTAssertEqual(refreshed.brand, "My brand")
        XCTAssertEqual(refreshed.barcode, barcode)
        XCTAssertEqual(refreshed.source, .off)
        XCTAssertEqual(refreshed.basis, .g)
        XCTAssertNil(refreshed.servingLabel)
        XCTAssertEqual(refreshed.per100OrServing, fresh.per100OrServing)
        XCTAssertEqual(refreshed.portions, fresh.portions)
        XCTAssertEqual(refreshed.notes, fresh.notes)
    }
}
