import GRDB
import XCTest
@testable import Trim

/// Tests against the bundled `cnf.sqlite` (file 69). Each test skips until
/// the file is built and added to Trim/Resources/.
final class CNFDatabaseTests: XCTestCase {
    private var url: URL!
    private var cnf: CNFDatabase!

    override func setUpWithError() throws {
        let bundled = Bundle.main.url(forResource: "cnf", withExtension: "sqlite")
        try XCTSkipIf(bundled == nil, "cnf.sqlite isn't bundled yet; build it with tools/build_cnf.py")
        url = bundled
        cnf = try XCTUnwrap(CNFDatabase.openBundled())
    }

    private func read<T>(_ block: (Database) throws -> T) throws -> T {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
        defer { try? queue.close() }
        return try queue.read(block)
    }

    func testOpensReadOnlyWithDeleteJournal() throws {
        XCTAssertEqual(try read { try String.fetchOne($0, sql: "PRAGMA journal_mode") }, "delete")
        XCTAssertThrowsError(try read { try $0.execute(sql: "DELETE FROM cnf_meta") })
    }

    func testHasMoreThanFiveThousandFoods() throws {
        XCTAssertGreaterThan(try read { try Int.fetchOne($0, sql: "SELECT count(*) FROM cnf_food") } ?? 0, 5000)
    }

    func testAppleHasAMediumMeasureNear182Grams() async throws {
        let results = try await cnf.search("apple")
        XCTAssertFalse(results.isEmpty, "FTS5 MATCH returned nothing")
        let mediums = try results.prefix(10).flatMap { try cnf.measures(foodID: $0.id) }
            .filter { $0.label.localizedCaseInsensitiveContains("medium") }
        XCTAssertTrue(mediums.contains { abs($0.grams - 182) <= 20 }, "\(mediums)")
    }

    func testEveryAliasFindsItsFood() async throws {
        let aliases = try read { try Row.fetchAll($0, sql: "SELECT term, food_id FROM cnf_alias") }
        for alias in aliases {
            let term: String = alias["term"]
            let foodID: Int = alias["food_id"]
            let results = try await cnf.search(term)
            XCTAssertEqual(results.first?.id, foodID, "alias \(term)")
            XCTAssertEqual(results.first?.viaAlias, true, "alias \(term)")
        }
    }

    /// "Apple, raw, with skin" (CNF 1696): fibre 1.9 g, sodium 1 mg,
    /// potassium 107 mg and vitamin C 4.6 mg per 100 g in CNF 2026.
    func testSearchAndLookupCarryLabelNutrients() async throws {
        let found = try await cnf.search("apple raw with skin")
        let apple = try XCTUnwrap(found.first { $0.id == 1696 })
        XCTAssertEqual(apple.per100g.fibre, 1.9)
        XCTAssertEqual(apple.per100g.sodium, 1)
        XCTAssertEqual(apple.per100g.potassium, 107)
        XCTAssertEqual(apple.per100g.vitaminC, 4.6)
        XCTAssertEqual(try cnf.food(id: 1696)?.per100g, apple.per100g)
        XCTAssertNil(try cnf.food(id: -1))
    }

    func testMetaHasEdition() throws {
        XCTAssertEqual(try cnf.meta()["edition"], "CNF 2026")
    }
}
