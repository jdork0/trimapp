import GRDB
import XCTest
@testable import Trim

@MainActor
final class FoodFormModelTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    private var db: AppDatabase!

    override func setUp() async throws {
        db = try AppDatabase.inMemory()
    }

    /// A granola bar typed from a label of 132 kcal per 28 g, so the stored
    /// per-100 values don't round-trip through one decimal place.
    private func savedBar() throws -> (food: Food, portions: [Portion]) {
        let perServing = Nutrients(kcal: 132, protein: 3, fat: 4.6, carbs: 20)
        let food = try db.saveFood(FoodDraft(
            name: "Granola bar", brand: "Acme", source: .manual, barcode: nil, cnfID: nil, basis: .g,
            servingLabel: nil, per100OrServing: AmountMath.per100(fromPerServing: perServing, servingAmount: 28),
            portions: [PortionValue(label: "1 bar", amount: 28), PortionValue(label: "1 box", amount: 168)]), id: nil)
        return (food, try db.portions(foodID: food.id!))
    }

    private func model(for saved: (food: Food, portions: [Portion])) -> FoodFormModel {
        FoodFormModel(draft: FoodDraft(food: saved.food, portions: saved.portions), foodID: saved.food.id, locale: locale)
    }

    private func reload(_ food: Food) throws -> (food: Food, portions: [Portion]) {
        let stored = try XCTUnwrap(db.reader.read { try Food.fetchOne($0, key: food.id!) })
        return (stored, try db.portions(foodID: food.id!))
    }

    func testSavingWithoutChangesKeepsEveryStoredValue() throws {
        let before = try savedBar()
        let form = model(for: before)
        XCTAssertEqual(form.servingLabel, "1 bar")
        XCTAssertEqual(form.servingAmount, "28")
        XCTAssertEqual(form.values[.kcal], "132")

        try form.save(to: db)
        let after = try reload(before.food)
        XCTAssertEqual(after.food.nutrients, before.food.nutrients)
        XCTAssertEqual(after.food.basis, .g)
        XCTAssertEqual(after.portions.map(\.value), before.portions.map(\.value))
    }

    func testChangingOnlyKcalLeavesMacrosExact() throws {
        let before = try savedBar()
        let form = model(for: before)
        form.values[.kcal] = "140"
        try form.save(to: db)

        let after = try reload(before.food).food
        XCTAssertEqual(after.kcal, 140 * 100 / 28, accuracy: 1e-9)
        XCTAssertEqual(after.protein, before.food.protein)
        XCTAssertEqual(after.fat, before.food.fat)
        XCTAssertEqual(after.carbs, before.food.carbs)
    }

    func testChangingServingAmountConvertsEveryValue() throws {
        let before = try savedBar()
        let form = model(for: before)
        form.servingAmount = "30"
        try form.save(to: db)

        let after = try reload(before.food)
        XCTAssertEqual(after.food.kcal, 132 * 100 / 30, accuracy: 1e-9)
        XCTAssertEqual(after.food.protein!, 3 * 100 / 30, accuracy: 1e-9)
        XCTAssertEqual(after.food.fat!, 4.6 * 100 / 30, accuracy: 1e-9)
        XCTAssertEqual(after.food.carbs!, 20 * 100 / 30, accuracy: 1e-9)
        XCTAssertEqual(after.portions.map(\.value), [
            PortionValue(label: "1 bar", amount: 30), PortionValue(label: "1 box", amount: 168),
        ])
    }

    func testPer100FoodWithoutPortionsStaysWithoutUntilServingIsFilled() throws {
        let food = try db.saveFood(FoodDraft(
            name: "Peanut butter", brand: nil, source: .off, barcode: "0068100084245", cnfID: nil, basis: .g,
            servingLabel: nil, per100OrServing: Nutrients(kcal: 625, protein: 25, fat: 50, carbs: 18.75)), id: nil)
        let form = FoodFormModel(draft: FoodDraft(food: food, portions: []), foodID: food.id, locale: locale)
        XCTAssertTrue(form.loadedPer100)
        XCTAssertEqual(form.servingAmount, "")
        XCTAssertEqual(form.values[.kcal], "625")
        XCTAssertEqual(form.basis, .g)

        try form.save(to: db)
        var after = try reload(food)
        XCTAssertTrue(after.portions.isEmpty)
        XCTAssertEqual(after.food.nutrients, food.nutrients)

        form.servingLabel = "2 tbsp"
        form.servingAmount = "32"
        try form.save(to: db)
        after = try reload(food)
        XCTAssertEqual(after.portions.map(\.value), [PortionValue(label: "2 tbsp", amount: 32)])
        XCTAssertEqual(after.food.basis, .g)
        XCTAssertEqual(after.food.nutrients, food.nutrients, "the values are known per 100 g")
    }

    // MARK: Nutrition Facts nutrients

    /// A CNF-style food per 100 g with no portions, with sodium and a small
    /// iron value.
    private func savedPer100() throws -> (food: Food, portions: [Portion]) {
        let food = try db.saveFood(FoodDraft(
            name: "Oats", brand: nil, source: .cnf, barcode: nil, cnfID: 1, basis: .g, servingLabel: nil,
            per100OrServing: Nutrients(kcal: 379, protein: 13, fat: 6.5, carbs: 68, sodium: 6, iron: 0.04),
            portions: []), id: nil)
        return (food, try db.portions(foodID: food.id!))
    }

    func testTypedNutrientPerServingIsStoredPer100() throws {
        let form = FoodFormModel(name: "Crackers", locale: locale)
        form.visibleNutrients = [.sodium]
        form.servingLabel = "6 crackers"
        form.servingAmount = "30"
        form.values[.kcal] = "130"
        form.values[.sodium] = "240"
        let saved = try form.save(to: db)
        XCTAssertEqual(try XCTUnwrap(saved.sodium), 800, accuracy: 1e-9)
        XCTAssertNil(saved.fibre)
    }

    func testHiddenNutrientsKeepTheirValuesWhenTheServingChanges() throws {
        let before = try savedPer100()
        let form = model(for: before)
        XCTAssertTrue(form.visibleNutrients.isEmpty)
        // A hidden value stays per 100 g when a serving is added.
        form.servingLabel = "1 cup"
        form.servingAmount = "40"
        try form.save(to: db)
        var after = try reload(before.food).food
        XCTAssertEqual(after.sodium, 6)
        XCTAssertEqual(after.iron, 0.04)

        // And again when the serving amount changes.
        let again = model(for: try reload(before.food))
        again.servingAmount = "80"
        try again.save(to: db)
        after = try reload(before.food).food
        XCTAssertEqual(after.sodium, 6)
        XCTAssertEqual(after.iron, 0.04)
    }

    func testHiddenNutrientIsConvertedWhenTheBasisChanges() throws {
        let food = try db.saveFood(FoodDraft(
            name: "Bar", brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .serving,
            servingLabel: "1 bar", per100OrServing: Nutrients(kcal: 200, protein: 5, fat: 8, carbs: 25, sodium: 150),
            portions: []), id: nil)
        let form = model(for: (food, []))
        form.servingAmount = "50"
        let saved = try form.save(to: db)
        XCTAssertEqual(saved.basis, .g)
        XCTAssertEqual(try XCTUnwrap(saved.sodium), 300, accuracy: 1e-9)
    }

    /// Per 100 g with a 40 g first portion, then the amount is cleared: the
    /// food becomes per serving and hidden sodium 6 mg per 100 g is 2.4 mg
    /// per serving.
    func testHiddenNutrientIsConvertedWhenAPer100FoodBecomesPerServing() throws {
        let food = try db.saveFood(FoodDraft(
            name: "Oats", brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .g, servingLabel: nil,
            per100OrServing: Nutrients(kcal: 379, protein: 13, fat: 6.5, carbs: 68, sodium: 6),
            portions: [PortionValue(label: "1/2 cup", amount: 40)]), id: nil)
        let form = model(for: (food, try db.portions(foodID: food.id!)))
        XCTAssertEqual(form.servingAmount, "40")
        form.servingAmount = ""
        let saved = try form.save(to: db)
        XCTAssertEqual(saved.basis, .serving)
        XCTAssertEqual(try XCTUnwrap(saved.sodium), 2.4, accuracy: 1e-9)
    }

    /// Per 100 g with no portion: the form keeps it per 100 g even with a
    /// serving label and no amount, so a hidden value is kept as it is. (The
    /// conversion's no-amount case can't be reached from the form.)
    func testHiddenNutrientIsKeptWhenAPer100FoodHasNoPortion() throws {
        let food = try db.saveFood(FoodDraft(
            name: "Oats", brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .g, servingLabel: nil,
            per100OrServing: Nutrients(kcal: 379, protein: 13, fat: 6.5, carbs: 68, sodium: 6),
            portions: []), id: nil)
        let form = model(for: (food, []))
        form.servingLabel = "1 bowl"
        form.servingAmount = ""
        let saved = try form.save(to: db)
        XCTAssertEqual(saved.basis, .g)
        XCTAssertEqual(saved.sodium, 6)
    }

    func testShownSmallNutrientSurvivesASave() throws {
        let before = try savedPer100()
        let form = model(for: before)
        form.visibleNutrients = Set(NutrientField.allCases)
        XCTAssertEqual(form.values[.iron], "0.04")
        form.values[.kcal] = "380"
        try form.save(to: db)
        XCTAssertEqual(try reload(before.food).food.iron, 0.04)
    }

    func testNegativeNutrientIsAProblemOnlyWhenShown() throws {
        let form = model(for: try savedPer100())
        form.values[.sodium] = "-1"
        XCTAssertEqual(form.problems, [])
        form.visibleNutrients = [.sodium]
        XCTAssertEqual(form.problems, ["Sodium must be empty or 0 or more."])
    }

    func testNegativeNutrientOnANewFoodIsAProblem() {
        let form = FoodFormModel(draft: per100Draft(), locale: locale)
        XCTAssertTrue(form.visibleNutrients.isEmpty)
        XCTAssertEqual(form.problems, [])
        form.values[.sodium] = "-1"
        XCTAssertEqual(form.problems, ["Sodium must be empty or 0 or more."])
        XCTAssertNil(form.draft())
    }

    /// With nothing visible in the settings, a new food still shows every
    /// nutrient, so its values can be checked. A saved food doesn't.
    func testANewFoodShowsEveryNutrient() throws {
        let fields = FoodFormModel.Field.allCases
        let blank = FoodFormModel(locale: locale)
        XCTAssertEqual(fields.filter(blank.isShown), fields)
        let scanned = FoodFormModel(draft: per100Draft(), locale: locale)
        XCTAssertEqual(fields.filter(scanned.isShown), fields)

        let edit = model(for: try savedPer100())
        XCTAssertEqual(fields.filter(edit.isShown), [.kcal, .fat, .carbs, .protein])
        edit.visibleNutrients = [.sodium]
        XCTAssertEqual(fields.filter(edit.isShown), [.kcal, .fat, .carbs, .protein, .sodium])
    }

    // MARK: Adding a serving to a food loaded per 100

    /// An Open Food Facts product per 100 g with no serving size.
    private func per100Draft() -> FoodDraft {
        FoodDraft(
            name: "Chips", brand: "Acme", source: .off, barcode: "0068100084245", cnfID: nil, basis: .g,
            servingLabel: nil,
            per100OrServing: Nutrients(kcal: 471.43, protein: 7.14, fat: 1, carbs: 71.43, sodium: 800, iron: 0.04))
    }

    func testAddingAServingConvertsTheShownValuesAndKeepsTheStoredOnes() throws {
        let draft = per100Draft()
        let form = FoodFormModel(draft: draft, locale: locale)
        XCTAssertEqual(form.values[.sodium], "800")
        form.servingLabel = "1 bar"
        form.servingAmount = "30"
        XCTAssertEqual(form.values[.kcal], "141")
        XCTAssertEqual(form.values[.fat], "0.3")
        XCTAssertEqual(form.values[.sodium], "240")
        XCTAssertEqual(form.values[.iron], "0.012")
        XCTAssertEqual(form.values[.fibre], "", "unknown stays unknown")

        let food = try form.save(to: db)
        XCTAssertEqual(food.nutrients, draft.per100OrServing)
        XCTAssertEqual(try db.portions(foodID: food.id!).map(\.value), [PortionValue(label: "1 bar", amount: 30)])
    }

    func testAnEditedValueIsNotConverted() throws {
        let form = FoodFormModel(draft: per100Draft(), locale: locale)
        form.values[.sodium] = "200"
        form.servingLabel = "1 bar"
        form.servingAmount = "30"
        XCTAssertEqual(form.values[.sodium], "200")
        XCTAssertEqual(form.values[.kcal], "141")
        let saved = try XCTUnwrap(form.draft()).per100OrServing
        XCTAssertEqual(try XCTUnwrap(saved.sodium), 200 * 100 / 30, accuracy: 1e-9)
        XCTAssertEqual(saved.kcal, 471.43)
    }

    /// Fat 1 g per 100 g is 0.03 g per 3 g, shown as "0": the same text as
    /// the user's own 0, which must still not be converted at 30 g.
    func testAnEditedValueIsNotConvertedWhenItMatchesWhileTyping() throws {
        let form = FoodFormModel(draft: per100Draft(), locale: locale)
        form.servingLabel = "1 bar"
        form.values[.fat] = "0"
        form.servingAmount = "3"
        form.servingAmount = "30"
        XCTAssertEqual(form.values[.fat], "0")
        XCTAssertEqual(form.draft()?.per100OrServing.fat, 0)
    }

    /// Typing the per-100 number back after the serving changed is an edit,
    /// so it is read as per 30 g.
    func testTypingTheLoadedNumberAfterAServingIsAnEdit() throws {
        let form = FoodFormModel(draft: per100Draft(), locale: locale)
        form.servingLabel = "1 bar"
        form.values[.sodium] = "80"
        form.servingAmount = "30"
        form.values[.sodium] = "800"
        XCTAssertEqual(try XCTUnwrap(form.draft()?.per100OrServing.sodium), 800 * 100 / 30, accuracy: 1e-9)
    }

    func testConvertedValuesFollowTheAmountAsItIsTyped() {
        let form = FoodFormModel(draft: per100Draft(), locale: locale)
        let opened = form.draft()
        let loaded = form.values
        form.servingAmount = "3"
        XCTAssertEqual(form.values[.sodium], "24")
        XCTAssertEqual(form.values[.iron], "0.001")
        form.servingAmount = "30"
        XCTAssertEqual(form.values[.sodium], "240")
        XCTAssertEqual(form.values[.iron], "0.012")
        form.servingAmount = "0"
        XCTAssertEqual(form.values[.sodium], "240", "an amount of 0 changes nothing")
        form.servingAmount = ""
        XCTAssertEqual(form.values, loaded)
        XCTAssertFalse(form.hasChanges(since: opened))
    }

    /// Per 5 g, the rounded texts (3 kcal; 0.2, 0.2 and 0.3 g) are over 20%
    /// apart, but the food's own values aren't.
    func testConvertedValuesAreCheckedUnrounded() {
        let form = FoodFormModel(
            draft: FoodDraft(
                name: "Mustard", brand: nil, source: .off, barcode: nil, cnfID: nil, basis: .g, servingLabel: nil,
                per100OrServing: Nutrients(kcal: 66, protein: 4.4, fat: 4, carbs: 5.3)),
            locale: locale)
        XCTAssertNil(form.warning)
        form.servingAmount = "5"
        XCTAssertEqual(form.values[.kcal], "3")
        XCTAssertNil(form.warning)

        form.values[.kcal] = "9"
        guard case .mismatch(let stated, let computed) = form.warning else {
            return XCTFail("a typed value is checked as typed")
        }
        XCTAssertEqual(stated, 9)
        XCTAssertEqual(computed, 74.8 * 5 / 100, accuracy: 1e-9)

        // An invalid amount keeps the texts per 5 g, and so the check.
        form.servingAmount = "0"
        XCTAssertEqual(form.values[.fat], "0.2")
        guard case .mismatch(_, let unchanged) = form.warning else {
            return XCTFail("still per 5 g")
        }
        XCTAssertEqual(unchanged, computed, accuracy: 1e-9)
    }

    /// Turning a nutrient on while the form is open shows it per the serving.
    func testANutrientShownAfterAServingIsAddedIsConverted() throws {
        let form = model(for: try savedPer100())
        form.servingLabel = "1 cup"
        form.servingAmount = "40"
        form.visibleNutrients = [.sodium]
        XCTAssertEqual(form.values[.sodium], "2.4")
        XCTAssertEqual(form.draft()?.per100OrServing.sodium, 6)
    }

    func testPerServingFoodWithoutLabelFailsValidation() {
        let form = FoodFormModel(
            draft: FoodDraft(
                name: "Cookie", brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .serving,
                servingLabel: nil, per100OrServing: Nutrients(kcal: 80)),
            locale: locale)
        XCTAssertEqual(form.basis, .serving)
        XCTAssertFalse(form.problems.isEmpty)
        XCTAssertNil(form.draft())

        form.servingLabel = "1 cookie"
        XCTAssertEqual(form.problems, [])
        XCTAssertEqual(form.draft()?.servingLabel, "1 cookie")
    }

    /// A food typed into the blank form is listed in the Foods tab; a search
    /// or scan result checked in the form isn't; editing keeps the value.
    func testOnlyTheBlankFormSavesAListedFood() throws {
        let typed = FoodFormModel(name: "Muffin", locale: locale)
        typed.servingLabel = "1 muffin"
        typed.values = [.kcal: "380"]
        XCTAssertTrue(try typed.save(to: db).listed)

        let scanned = FoodFormModel(
            draft: FoodDraft(
                name: "Bar", brand: "Acme", source: .off, barcode: "0012345678905", cnfID: nil, basis: .serving,
                servingLabel: "1 bar", per100OrServing: Nutrients(kcal: 190, protein: 4, fat: 7, carbs: 29)),
            locale: locale)
        let saved = try scanned.save(to: db)
        XCTAssertFalse(saved.listed)

        try db.setFoodListed(id: saved.id!, listed: true)
        let edit = model(for: try reload(saved))
        edit.name = "Granola bar"
        try edit.save(to: db)
        XCTAssertTrue(try reload(saved).food.listed, "editing keeps the stored value")
    }

    func testBlankFormBuildsPerServingOrPer100Draft() throws {
        let form = FoodFormModel(name: "Muffin", locale: locale)
        form.servingLabel = "1 muffin"
        form.values = [.kcal: "380", .fat: "18", .carbs: "50", .protein: ""]
        let perServing = try XCTUnwrap(form.draft())
        XCTAssertEqual(perServing.basis, .serving)
        XCTAssertEqual(perServing.per100OrServing, Nutrients(kcal: 380, protein: nil, fat: 18, carbs: 50))
        XCTAssertTrue(perServing.portions.isEmpty)

        form.servingAmount = "95"
        let per100 = try XCTUnwrap(form.draft())
        XCTAssertEqual(per100.basis, .g)
        XCTAssertEqual(per100.per100OrServing.kcal, 380 * 100 / 95, accuracy: 1e-9)
        XCTAssertNil(per100.per100OrServing.protein)
        XCTAssertEqual(per100.portions, [PortionValue(label: "1 muffin", amount: 95)])
    }

    func testValidationMessages() {
        let form = FoodFormModel(locale: locale)
        XCTAssertTrue(form.problems.contains("Enter a name."))
        XCTAssertTrue(form.problems.contains("Enter calories of 0 or more."))
        form.name = "Soup"
        form.servingLabel = "1 bowl"
        form.servingAmount = "0"
        form.values = [.kcal: "120", .fat: "-1"]
        XCTAssertTrue(form.problems.contains("The serving amount must be above 0."))
        XCTAssertTrue(form.problems.contains("Fat must be empty or 0 or more."))
    }

    func testDisplayPrecision() {
        let form = FoodFormModel(
            draft: FoodDraft(
                name: "Bar", brand: nil, source: .manual, barcode: nil, cnfID: nil, basis: .serving,
                servingLabel: "1 bar", per100OrServing: Nutrients(kcal: 143.36, protein: 3.25, fat: 5, carbs: nil)),
            locale: locale)
        XCTAssertEqual(form.values[.kcal], "143")
        XCTAssertEqual(form.values[.protein], "3.3")
        XCTAssertEqual(form.values[.fat], "5")
        XCTAssertEqual(form.values[.carbs], "")
    }

    func testCalorieWarningUsesTypedValues() {
        let form = FoodFormModel(name: "Bar", locale: locale)
        form.values = [.kcal: "100", .protein: "0", .fat: "0", .carbs: "19.75"]
        XCTAssertEqual(form.warning, .mismatch(stated: 100, computed: 79))
        form.values[.carbs] = "25"
        XCTAssertNil(form.warning)
    }

    /// "Refresh from Open Food Facts": the form shows the new values, keeps
    /// the food, its typed name and brand, and saves the values exactly.
    func testRefreshLoadsOpenFoodFactsValuesAndSavesThemExactly() throws {
        let saved = try savedBar()
        let form = model(for: saved)
        form.name = "My bar"
        let fresh = FoodDraft(
            name: "Chewy Granola Bar", brand: "Other", source: .off, barcode: "0068100084245", cnfID: nil, basis: .g,
            servingLabel: nil, per100OrServing: Nutrients(kcal: 471.43, protein: 7.14, fat: 16.43, carbs: 71.43),
            portions: [PortionValue(label: "1 bar (28 g)", amount: 28)], notes: [.convertedFromKJ])

        let refreshed = form.refreshed(with: fresh)
        XCTAssertEqual(refreshed.foodID, saved.food.id)
        XCTAssertEqual(refreshed.name, "My bar")
        XCTAssertEqual(refreshed.brand, "Acme")
        XCTAssertEqual(refreshed.notes, [.convertedFromKJ])

        let food = try refreshed.save(to: db)
        XCTAssertEqual(food.id, saved.food.id)
        XCTAssertEqual(food.name, "My bar")
        XCTAssertEqual(food.source, .off)
        XCTAssertEqual(food.nutrients, fresh.per100OrServing)
        XCTAssertEqual(try db.portions(foodID: food.id!).map(\.value), fresh.portions)
    }

    // MARK: Unsaved changes

    func testHasChangesFollowsEdits() throws {
        let form = model(for: try savedBar())
        let opened = form.draft()
        XCTAssertFalse(form.hasChanges(since: opened), "just opened")

        form.name = "My bar"
        XCTAssertTrue(form.hasChanges(since: opened), "name")
        form.name = "Granola bar"
        XCTAssertFalse(form.hasChanges(since: opened), "name put back")

        let kcal = form.values[.kcal]
        form.values[.kcal] = "140"
        XCTAssertTrue(form.hasChanges(since: opened), "kcal")
        form.values[.kcal] = kcal
        XCTAssertFalse(form.hasChanges(since: opened), "kcal put back")

        form.extraPortions[0].amount = "170"
        XCTAssertTrue(form.hasChanges(since: opened), "portion")
    }

    func testHasChangesWhileTheFormCannotBeSaved() throws {
        let form = model(for: try savedBar())
        let opened = form.draft()
        form.values[.kcal] = ""
        XCTAssertNil(form.draft())
        XCTAssertTrue(form.hasChanges(since: opened))
        XCTAssertTrue(form.hasChanges(since: nil))
    }

    /// A refresh replaces the model, so it is compared with the draft from
    /// before it. Notes are never saved, so a new note isn't a change.
    func testHasChangesAfterARefreshOnlyWhenASavedValueChanged() throws {
        let draft = FoodDraft(
            name: "Bar", brand: "Acme", source: .off, barcode: "0068100084245", cnfID: nil, basis: .g,
            servingLabel: nil, per100OrServing: Nutrients(kcal: 471.43, protein: 7.14, fat: 16.43, carbs: 71.43),
            portions: [PortionValue(label: "1 bar (28 g)", amount: 28)])
        let food = try db.saveFood(draft, id: nil)
        let form = model(for: (food, try db.portions(foodID: food.id!)))
        let opened = form.draft()

        var same = draft
        same.notes = [.convertedFromKJ]
        XCTAssertFalse(form.refreshed(with: same).hasChanges(since: opened))

        var different = draft
        different.per100OrServing.kcal = 480
        XCTAssertTrue(form.refreshed(with: different).hasChanges(since: opened))
    }
}
