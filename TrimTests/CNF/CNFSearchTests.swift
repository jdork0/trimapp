import GRDB
import XCTest
@testable import Trim

/// `CNFDatabase` against a small hand-built file with the schema from file
/// 53. The bundled file is tested in M2 (file 69).
final class CNFSearchTests: XCTestCase {
    private var folder: URL!
    private var cnf: CNFDatabase!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "CNFSearchTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appending(path: "cnf.sqlite").path(percentEncoded: false)
        let queue = try DatabaseQueue(path: path)
        try queue.write { db in
            try db.execute(sql: """
                CREATE TABLE cnf_food(id INTEGER PRIMARY KEY, name TEXT NOT NULL, kcal REAL NOT NULL, protein REAL, fat REAL, carbs REAL);
                CREATE TABLE cnf_measure(food_id INTEGER NOT NULL, label TEXT NOT NULL, grams REAL NOT NULL);
                CREATE TABLE cnf_alias(term TEXT NOT NULL, food_id INTEGER NOT NULL);
                CREATE VIRTUAL TABLE cnf_search USING fts5(food_id UNINDEXED, kind UNINDEXED, text, tokenize = 'unicode61 remove_diacritics 2');
                CREATE TABLE cnf_meta(key TEXT PRIMARY KEY, value TEXT);
                INSERT INTO cnf_food VALUES
                    (1, 'Apple, raw, with skin', 52, 0.3, 0.2, 13.8),
                    (2, 'Applesauce, canned, unsweetened', 42, 0.2, 0.1, 11.3),
                    (3, 'Egg, whole, raw, fresh', 143, 12.6, 9.5, 0.7),
                    (4, 'Eggplant, raw', 25, 1.0, 0.2, 5.9),
                    (5, 'Crème fraîche', 393, 2.4, 41, 2.9);
                INSERT INTO cnf_measure VALUES (1, '1 medium', 182), (1, '1 cup, sliced', 109), (3, '1 large', 50);
                INSERT INTO cnf_alias VALUES ('egg', 3);
                INSERT INTO cnf_search(food_id, kind, text) SELECT id, 'name', name FROM cnf_food;
                INSERT INTO cnf_search(food_id, kind, text) SELECT food_id, 'alias', term FROM cnf_alias;
                INSERT INTO cnf_meta VALUES ('edition', 'CNF 2015'), ('built_at', '2026-12-08');
                """)
        }
        try queue.close()
        cnf = try CNFDatabase(path: path)
    }

    override func tearDownWithError() throws {
        cnf = nil
        try? FileManager.default.removeItem(at: folder)
    }

    func testPrefixSearchFindsBothApples() async throws {
        let results = try await cnf.search("appl")
        XCTAssertEqual(Set(results.map(\.id)), [1, 2])
        XCTAssertEqual(results.first?.per100g, Nutrients(kcal: 52, protein: 0.3, fat: 0.2, carbs: 13.8))
    }

    func testEveryWordMustMatch() async throws {
        let results = try await cnf.search("apple canned")
        XCTAssertEqual(results.map(\.id), [2])
    }

    func testAliasHitIsMarkedAndListedOnce() async throws {
        let results = try await cnf.search("Egg")
        XCTAssertEqual(results.map(\.id), [3, 4])
        XCTAssertTrue(results[0].viaAlias)
        XCTAssertFalse(results[1].viaAlias)
    }

    func testAccentsAreIgnored() async throws {
        let results = try await cnf.search("creme")
        XCTAssertEqual(results.map(\.id), [5])
    }

    func testPunctuationOnlyQueryReturnsNothing() async throws {
        let results = try await cnf.search(" , - ")
        XCTAssertEqual(results, [])
        XCTAssertNil(CNFDatabase.matchExpression("  ! "))
        XCTAssertEqual(CNFDatabase.matchExpression("say \"hi\" 2%"), "\"say\"* \"\"\"hi\"\"\"* \"2%\"*")
    }

    func testQuoteInQueryDoesNotBreakTheSearch() async throws {
        // The tokenizer treats the quote as a separator, so this is "apple".
        let results = try await cnf.search("apple\"")
        XCTAssertEqual(Set(results.map(\.id)), [1, 2])
    }

    func testMeasuresInFileOrderAndDraft() throws {
        let measures = try cnf.measures(foodID: 1)
        XCTAssertEqual(measures, [CNFMeasure(label: "1 medium", grams: 182), CNFMeasure(label: "1 cup, sliced", grams: 109)])

        let apple = CNFFood(id: 1, name: "Apple, raw, with skin", per100g: Nutrients(kcal: 52))
        let draft = CNFMapper.draft(food: apple, measures: measures, shortName: "Apple")
        XCTAssertEqual(draft.name, "Apple")
        XCTAssertEqual(draft.source, .cnf)
        XCTAssertEqual(draft.cnfID, 1)
        XCTAssertEqual(draft.basis, .g)
        XCTAssertEqual(draft.portions.first, PortionValue(label: "1 medium", amount: 182))
    }

    func testMeta() throws {
        XCTAssertEqual(try cnf.meta()["edition"], "CNF 2015")
    }

    func testMissingBundleFileGivesNil() {
        XCTAssertNil(CNFDatabase.openBundled(bundle: Bundle(for: Self.self)))
    }
}
