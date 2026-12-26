import XCTest
@testable import Trim

final class ExerciseMathTests: XCTestCase {
    private func kcal(_ kind: ExerciseKind, _ km: Double, _ kg: Double?) -> Double? {
        ExerciseMath.activeKcal(kind: kind, distanceKm: km, weightKg: kg)
    }

    func testRunAndWalkScaleWithWeightAndDistance() throws {
        XCTAssertEqual(try XCTUnwrap(kcal(.run, 5, 80)), 400, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(kcal(.walk, 5, 80)), 200, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(kcal(.run, 10, 60)), 600, accuracy: 1e-9)
    }

    /// The ACSM equation for running, less its resting part, at two speeds.
    func testTheRunRateIsTheACSMEquationWithoutRest() throws {
        for metresPerMinute in [130.0, 200] {
            let minutes = 5000 / metresPerMinute
            let gross = (0.2 * metresPerMinute + 3.5) * 80 * minutes / 1000 * 5
            let rest = 3.5 * 80 * minutes / 1000 * 5
            XCTAssertEqual(try XCTUnwrap(kcal(.run, 5, 80)), gross - rest, accuracy: 1e-9)
        }
    }

    func testWithoutAWeightItUsesTheDefault() throws {
        XCTAssertEqual(try XCTUnwrap(kcal(.run, 5, nil)), 350, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(kcal(.walk, 5, nil)), 175, accuracy: 1e-9)
    }

    func testNoEstimateForOtherOrADistanceNotAboveZero() {
        XCTAssertNil(kcal(.other, 5, 80))
        XCTAssertNil(kcal(.run, 0, 80))
        XCTAssertNil(kcal(.walk, -1, 80))
    }

    /// A sync can change the weight while the form is open.
    @MainActor
    func testANewWeightUpdatesTheEstimateButNotATypedNumber() {
        let date = LocalDate(year: 2026, month: 12, day: 21)
        let old = WeightPoint(date: date, value: 80), new = WeightPoint(date: date, value: 82.4)
        func text(_ text: String, _ kind: ExerciseKind = .run, km: Double? = 5, from: WeightPoint?, to: WeightPoint?) -> String {
            ExerciseFormSheet.kcalText(text, kind: kind, distanceKm: km, from: from, to: to)
        }
        XCTAssertEqual(text("400", from: old, to: new), "412")
        XCTAssertEqual(text("200", .walk, from: old, to: new), "206")
        XCTAssertEqual(text("350", from: nil, to: new), "412", "the first weight")
        XCTAssertEqual(text("400", from: old, to: nil), "350", "the only weight was deleted")
        XCTAssertEqual(text("390", from: old, to: new), "390", "typed")
        XCTAssertEqual(text("", from: old, to: new), "", "cleared")
        XCTAssertEqual(text("", km: nil, from: old, to: new), "", "no distance")
        XCTAssertEqual(text("400", .other, from: old, to: new), "400")
        XCTAssertEqual(text("", .other, from: old, to: new), "")
    }

    @MainActor
    func testTheNoteNamesTheWeightUsed() {
        let locale = Locale(identifier: "en_CA")
        let point = WeightPoint(date: LocalDate(year: 2026, month: 12, day: 21), value: 82.4)
        XCTAssertTrue(ExerciseFormSheet.estimateNote(weight: point, locale: locale).contains("your weight of 82.4 kg"))
        XCTAssertTrue(ExerciseFormSheet.estimateNote(weight: nil, locale: locale).contains("a typical weight of 70 kg."))
    }
}
