import XCTest
@testable import Trim

final class AddFoodSegmentTests: XCTestCase {
    private typealias Segment = AddFoodSheet.Segment

    private let day = LocalDate(year: 2026, month: 12, day: 18)

    func testLoggingOffersEveryList() {
        XCTAssertEqual(Segment.offered(for: .log(day, .lunch)), [.recent, .foods, .meals, .recipes])
    }

    func testAMealIsNotOfferedMeals() {
        XCTAssertEqual(
            Segment.offered(for: .meal(id: 1, name: "Lunch", isRecipe: false)), [.recent, .foods, .recipes])
    }

    func testARecipeIsOfferedOnlyFoods() {
        XCTAssertEqual(Segment.offered(for: .meal(id: 1, name: "Chili", isRecipe: true)), [.recent, .foods])
    }

    /// The sheet opens on Recent, so every destination must offer it.
    func testRecentIsAlwaysFirst() {
        let destinations: [AddFoodSheet.Destination] = [
            .log(day, .lunch),
            .meal(id: 1, name: "Lunch", isRecipe: false),
            .meal(id: 1, name: "Chili", isRecipe: true),
        ]
        for destination in destinations {
            XCTAssertEqual(Segment.offered(for: destination).first, .recent, "\(destination)")
        }
    }
}
