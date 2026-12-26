import XCTest
@testable import Trim

final class UserDefaultsRemoveAllTests: XCTestCase {
    func testRemovesEveryValueInTheDomain() throws {
        let suite = "UserDefaultsRemoveAllTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(1_000.0, forKey: "lastExportDate")
        defaults.set(false, forKey: "recentThisMealOnly")

        defaults.removeAllValues(inDomain: suite)

        XCTAssertNil(defaults.object(forKey: "lastExportDate"))
        XCTAssertNil(defaults.object(forKey: "recentThisMealOnly"))
    }
}
