import XCTest
@testable import Trim

final class NutrientTotalsTests: XCTestCase {
    private let day = LocalDate(year: 2026, month: 12, day: 14)

    /// 100 g of a food, so its values are its totals.
    private func food(_ name: String, _ values: Nutrients) -> LogEntry {
        var entry = LogEntry(
            date: day, slot: .lunch, createdAt: 0, kind: .food, foodId: 1, name: name, source: .cnf,
            basis: .g, kcal: 0, quantity: 100, unitCode: "base")
        entry.nutrients = values
        return entry
    }

    private func quick(kcal: Double) -> LogEntry {
        LogEntry(
            date: day, slot: .snacks, createdAt: 0, kind: .quick, name: "Quick add", basis: .serving,
            kcal: kcal, protein: 0, fat: 0, carbs: 0, quantity: 1, unitCode: "serving")
    }

    private func row(_ totals: NutrientTotals, _ title: String) throws -> NutrientTotals.Row {
        try XCTUnwrap(totals.rows.first { $0.title == title }, title)
    }

    func testRowsFollowTheLabelWithSubRowsIndented() {
        let totals = NutrientTotals.compute(entries: [])
        XCTAssertEqual(
            totals.rows.map(\.title),
            ["Fat", "Saturated", "Trans", "Carbohydrate", "Fibre", "Sugars", "Protein",
             "Cholesterol", "Sodium", "Potassium", "Calcium", "Iron",
             "Vitamin A", "Vitamin D", "Vitamin C", "Folate", "Vitamin B12"])
        XCTAssertEqual(
            totals.rows.filter(\.indented).map(\.title), ["Saturated", "Trans", "Fibre", "Sugars"])
        XCTAssertEqual(totals.rows.filter { $0.field == nil }.map(\.title), ["Fat", "Carbohydrate", "Protein"])
        XCTAssertEqual(totals.rows.first { $0.title == "Sodium" }?.unit, "mg")
        XCTAssertEqual(totals.rows.first { $0.title == "Fibre" }?.unit, "g")
        XCTAssertEqual(totals.rows.first { $0.title == "Folate" }?.unit, "µg")
        XCTAssertEqual(totals.rows.first { $0.title == "Vitamin C" }?.unit, "mg")
    }

    func testUnknownValuesAddZero() throws {
        let apple = food("Apple", Nutrients(kcal: 52, protein: 0.3, fat: 0.2, carbs: 14, sodium: 1, fibre: 2.4))
        let bread = food("Bread", Nutrients(kcal: 250, protein: 9, fat: nil, carbs: 48, sodium: 450))
        let totals = NutrientTotals.compute(entries: [apple, bread])
        XCTAssertEqual(totals.kcal, 302, accuracy: 1e-9)
        XCTAssertEqual(try row(totals, "Sodium").total, 451, accuracy: 1e-9)
        XCTAssertEqual(try row(totals, "Fibre").total, 2.4, accuracy: 1e-9)
        XCTAssertEqual(try row(totals, "Fat").total, 0.2, accuracy: 1e-9)
        XCTAssertEqual(try row(totals, "Iron").total, 0)
    }

    func testAQuickAddAddsOnlyCalories() throws {
        let totals = NutrientTotals.compute(entries: [quick(kcal: 300)])
        XCTAssertEqual(totals.kcal, 300)
        for row in totals.rows {
            XCTAssertEqual(row.total, 0, row.title)
        }
    }

    func testDrinksAddKcalAndCarbs() throws {
        let beer = DrinkEntry(
            date: day, createdAt: 0, type: .beer, subtype: "regular", abv: 5, volumeMl: 341, count: 1,
            kcal: 143, carbs: 12.3)
        let totals = NutrientTotals.compute(entries: [], drinks: [beer])
        XCTAssertEqual(totals.kcal, 143)
        XCTAssertEqual(try row(totals, "Carbohydrate").total, 12.3, accuracy: 1e-9)
        XCTAssertEqual(try row(totals, "Fat").total, 0)
    }

    // MARK: Averaged

    func testAveragedDividesEveryTotal() throws {
        let apple = food("Apple", Nutrients(kcal: 52, protein: 0.3, fat: 0.2, carbs: 14, sodium: 1, fibre: 2.4))
        let bread = food("Bread", Nutrients(kcal: 250, protein: 9, fat: 3, carbs: 48, sodium: 450))
        let totals = NutrientTotals.compute(entries: [apple, bread])
        let average = totals.averaged(over: 2)
        XCTAssertEqual(average.kcal, 151, accuracy: 1e-9)
        XCTAssertEqual(average.rows.map(\.title), totals.rows.map(\.title))
        for (half, whole) in zip(average.rows, totals.rows) {
            XCTAssertEqual(half.total, whole.total / 2, accuracy: 1e-9, half.title)
        }
        XCTAssertEqual(try row(average, "Sodium").total, 225.5, accuracy: 1e-9)
    }

    func testAveragedOverZeroDaysChangesNothing() {
        let totals = NutrientTotals.compute(entries: [food("Apple", Nutrients(kcal: 52, protein: 0.3, fat: 0.2, carbs: 14))])
        XCTAssertEqual(totals.averaged(over: 0), totals)
        XCTAssertEqual(totals.averaged(over: -1), totals)
    }
}
