import SwiftUI
import XCTest
@testable import Trim

final class AccentColourTests: XCTestCase {
    func testNoPickedColourGivesTheDefaultBlues() {
        for stored in ["", "nonsense"] {
            for contrast in [0, BoxContrast.standard] {
                let pair = AccentColour.pair(for: stored, boxContrast: contrast)
                XCTAssertEqual(pair.light.string, "0066CC")
                XCTAssertEqual(pair.dark.string, "5CB0FF")
            }
        }
    }

    func testEveryPickedColourIsReadableInLightAndDark() {
        let steps: [UInt32] = [0x00, 0x33, 0x66, 0x99, 0xCC, 0xFF]
        for red in steps {
            for green in steps {
                for blue in steps {
                    let picked = RGB(hex: red << 16 | green << 8 | blue).string
                    let pair = AccentColour.pair(for: picked, boxContrast: 0)
                    XCTAssertGreaterThanOrEqual(pair.light.contrast(with: AccentColour.paper.light), 4.5, picked)
                    XCTAssertGreaterThanOrEqual(pair.dark.contrast(with: AccentColour.paper.dark), 7, picked)
                    assertReadableOnPageAndBox(picked)
                }
            }
        }
    }

    func testTheDefaultBluesAreReadableAtEveryBoxContrast() {
        assertReadableOnPageAndBox("")
    }

    private func assertReadableOnPageAndBox(_ stored: String, line: UInt = #line) {
        for contrast in [0, 0.5, 1] {
            let pair = AccentColour.pair(for: stored, boxContrast: contrast)
            for background in [BoxContrast.page(contrast), BoxContrast.box(contrast)] {
                let message = "\(stored) at \(contrast)"
                XCTAssertGreaterThanOrEqual(pair.light.contrast(with: background.light), 4.5, message, line: line)
                XCTAssertGreaterThanOrEqual(pair.dark.contrast(with: background.dark), 7, message, line: line)
            }
        }
    }

    func testAReadableColourIsKeptAsPicked() {
        XCTAssertEqual(AccentColour.pair(for: "0040C0", boxContrast: 0).light.string, "0040C0")
        XCTAssertEqual(AccentColour.pair(for: "FFD000", boxContrast: 0).dark.string, "FFD000")
    }

    func testAColourSurvivesBeingStored() {
        XCTAssertEqual(RGB(Color(red: 1, green: 0.4, blue: 0)).string, "FF6600")
    }

    /// The picker offers Display P3 colours, whose sRGB components can be below
    /// 0 or above 1.
    func testAColourOutsideSRGBIsStoredAsTheNearestInIt() {
        let stored = RGB(Color(.displayP3, red: 1, green: 0, blue: 0)).string
        XCTAssertEqual(stored, "FF0000")
        XCTAssertNotNil(RGB(string: stored))
    }
}
