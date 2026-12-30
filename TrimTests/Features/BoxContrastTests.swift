import XCTest
@testable import Trim

final class BoxContrastTests: XCTestCase {
    func testWithNoContrastPageAndBoxArePaper() {
        for pair in [BoxContrast.page(0), BoxContrast.box(0)] {
            XCTAssertEqual(pair.light.string, "F9F9F5")
            XCTAssertEqual(pair.dark.string, "0E0E0D")
        }
    }

    /// The system's grouped backgrounds, and the rows on them.
    func testTheDefaultIsAboutTheContrastOfTheStandardTheme() {
        let light = RGB(hex: 0xFFFFFF).contrast(with: RGB(hex: 0xF2F2F7))
        let dark = RGB(hex: 0x1C1C1E).contrast(with: RGB(hex: 0x000000))
        XCTAssertEqual(ratios(BoxContrast.standard).light, light, accuracy: 0.02)
        XCTAssertEqual(ratios(BoxContrast.standard).dark, dark, accuracy: 0.02)
    }

    func testEachStepOfTheSliderAddsContrast() {
        let steps = (0...10).map { ratios(Double($0) / 10) }
        for (step, next) in zip(steps, steps.dropFirst()) {
            XCTAssertGreaterThan(next.light, step.light)
            XCTAssertGreaterThan(next.dark, step.dark)
        }
    }

    func testAValueOutsideTheRangeIsTheNearestEnd() {
        for (value, end) in [(-1.0, 0.0), (2.0, 1.0)] {
            XCTAssertEqual(BoxContrast.page(value).light, BoxContrast.page(end).light)
            XCTAssertEqual(BoxContrast.page(value).dark, BoxContrast.page(end).dark)
            XCTAssertEqual(BoxContrast.box(value).light, BoxContrast.box(end).light)
            XCTAssertEqual(BoxContrast.box(value).dark, BoxContrast.box(end).dark)
        }
    }

    private func ratios(_ contrast: Double) -> (light: Double, dark: Double) {
        let (page, box) = (BoxContrast.page(contrast), BoxContrast.box(contrast))
        return (box.light.contrast(with: page.light), box.dark.contrast(with: page.dark))
    }
}
