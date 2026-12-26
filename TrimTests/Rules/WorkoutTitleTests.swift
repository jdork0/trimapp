import XCTest
@testable import Trim

final class WorkoutTitleTests: XCTestCase {
    private func title(
        indoor: Bool? = true, kilometers: Double? = 5.01, seconds: Double = 2100, locale: String = "en_CA"
    ) -> String {
        WorkoutTitle.title(
            "Run", indoor: indoor, kilometers: kilometers, seconds: seconds, locale: Locale(identifier: locale))
    }

    func testPlace() {
        XCTAssertEqual(title(), "Indoor Run (5.01km / 35:00)")
        XCTAssertEqual(title(indoor: false), "Outdoor Run (5.01km / 35:00)")
        XCTAssertEqual(title(indoor: nil), "Run (5.01km / 35:00)")
    }

    func testDistanceHasUpToTwoDecimals() {
        XCTAssertEqual(title(kilometers: 5), "Indoor Run (5km / 35:00)")
        XCTAssertEqual(title(kilometers: 5.104), "Indoor Run (5.1km / 35:00)")
        XCTAssertEqual(title(kilometers: 42.1951), "Indoor Run (42.2km / 35:00)")
        XCTAssertEqual(title(kilometers: 1234.5), "Indoor Run (1234.5km / 35:00)")
        XCTAssertEqual(title(locale: "fr_CA"), "Indoor Run (5,01km / 35:00)")
    }

    func testTime() {
        XCTAssertEqual(title(seconds: 45), "Indoor Run (5.01km / 0:45)")
        XCTAssertEqual(title(seconds: 2099.6), "Indoor Run (5.01km / 35:00)")
        XCTAssertEqual(title(seconds: 3599.6), "Indoor Run (5.01km / 1:00:00)")
        XCTAssertEqual(title(seconds: 3725), "Indoor Run (5.01km / 1:02:05)")
    }

    func testMissingDetailsAreLeftOut() {
        for kilometers in [nil, 0, 0.004, -1, .nan, .infinity] as [Double?] {
            XCTAssertEqual(title(kilometers: kilometers), "Indoor Run (35:00)", "\(String(describing: kilometers))")
        }
        for seconds in [0, 0.4, -5, .nan, .infinity, 1e30] {
            XCTAssertEqual(title(seconds: seconds), "Indoor Run (5.01km)", "\(seconds)")
        }
        XCTAssertEqual(title(indoor: nil, kilometers: nil, seconds: 0), "Run")
    }
}
