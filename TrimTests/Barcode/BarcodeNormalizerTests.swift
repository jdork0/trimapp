import XCTest
@testable import Trim

/// Expected keys were computed outside the app. The UPC-E rules were checked
/// against the published pair UPC-E 04252614 = UPC-A 042100005264.
final class BarcodeNormalizerTests: XCTestCase {
    private func normalize(_ raw: String, _ symbology: Symbology? = nil) -> BarcodeResult {
        BarcodeNormalizer.normalize(raw, symbology: symbology)
    }

    // MARK: UPC-A and EAN-13

    func testUPCAAsEAN13AndAs12DigitsGiveTheSameKey() {
        let key = BarcodeResult.product(key: "0068100084245")
        XCTAssertEqual(normalize("0068100084245", .ean13), key)
        XCTAssertEqual(normalize("068100084245", .ean13), key)
        XCTAssertEqual(normalize("068100084245"), key)
        XCTAssertEqual(normalize("0068100084245"), key)
    }

    func testEAN13IsKeptAsRead() {
        XCTAssertEqual(normalize("5000112546415", .ean13), .product(key: "5000112546415"))
    }

    // MARK: UPC-E

    func testUPCEExpansionForEachLastDigit() {
        let cases: [(upce: String, key: String)] = [
            ("04252614", "0042100005264"),  // the published pair
            ("01234505", "0012000003455"),  // last digit 0
            ("01234514", "0012100003454"),  // 1
            ("01234523", "0012200003453"),  // 2
            ("01234531", "0012300000451"),  // 3
            ("01234543", "0012340000053"),  // 4
            ("01234558", "0012345000058"),  // 5
            ("01234596", "0012345000096"),  // 9
            ("11234555", "0112345000055"),  // number system 1
        ]
        for (upce, key) in cases {
            XCTAssertEqual(normalize(upce, .upce), .product(key: key), upce)
        }
    }

    func testTyped6And7DigitUPCEGetAComputedCheckDigit() {
        XCTAssertEqual(normalize("425261"), .product(key: "0042100005264"))
        XCTAssertEqual(normalize("0425261"), .product(key: "0042100005264"))
        XCTAssertEqual(normalize("1123455"), .product(key: "0112345000055"))
    }

    func testTyped8DigitUPCEMatchesTheCameraRead() {
        XCTAssertEqual(normalize("04252614"), normalize("04252614", .upce))
        // Valid as both EAN-8 and UPC-E: a typed code is read as UPC-E.
        XCTAssertEqual(normalize("01234565"), normalize("01234565", .upce))
    }

    func testUPCEWithNumberSystemAbove1IsInvalid() {
        XCTAssertEqual(normalize("2123455"), .invalid)
    }

    // MARK: EAN-8

    func testEAN8IsPaddedTo13Digits() {
        XCTAssertEqual(normalize("96385074", .ean8), .product(key: "0000096385074"))
    }

    func testTyped8DigitStartingWith4StaysEAN8() {
        XCTAssertEqual(normalize("40063812"), .product(key: "0000040063812"))
    }

    // MARK: Invalid

    func testTyped14DigitCodeIsInvalid() {
        XCTAssertEqual(normalize("10068100084242"), .invalid)
    }

    func testTyped10And11DigitCodesAreInvalid() {
        XCTAssertEqual(normalize("6810008424"), .invalid)
        XCTAssertEqual(normalize("06810008424"), .invalid)
        XCTAssertEqual(normalize("68100084245"), .invalid)
    }

    func testBadCheckDigitIsInvalid() {
        XCTAssertEqual(normalize("0068100084246", .ean13), .invalid)
        XCTAssertEqual(normalize("068100084244"), .invalid)
        XCTAssertEqual(normalize("96385075", .ean8), .invalid)
        XCTAssertEqual(normalize("04252615", .upce), .invalid)
    }

    func testNonDigitsAndWrongLengthsForTheSymbologyAreInvalid() {
        XCTAssertEqual(normalize("", nil), .invalid)
        XCTAssertEqual(normalize("06810008424a"), .invalid)
        XCTAssertEqual(normalize("96385074", .ean13), .invalid)
        XCTAssertEqual(normalize("0068100084245", .ean8), .invalid)
    }

    // MARK: In-store labels

    func testInStorePrefixes() {
        XCTAssertEqual(normalize("212345678909"), .inStore, "UPC-A number system 2")
        XCTAssertEqual(normalize("0212345678909", .ean13), .inStore, "UPC-A 2 read as EAN-13")
        XCTAssertEqual(normalize("2012345678903", .ean13), .inStore, "EAN-13 prefix 20-29")
        XCTAssertEqual(normalize("01234565", .ean8), .inStore, "EAN-8 starting with 0")
        XCTAssertEqual(normalize("21234569", .ean8), .inStore, "EAN-8 starting with 2")
    }
}
