import GRDB
import XCTest
@testable import Trim

/// Tests against the bundled `off.sqlite`, built by `tools/build_off.py`.
final class OFFDatabaseTests: XCTestCase {
    private var url: URL!
    private var off: OFFDatabase!

    override func setUpWithError() throws {
        url = try XCTUnwrap(Bundle.main.url(forResource: "off", withExtension: "sqlite"), "off.sqlite isn't bundled")
        off = try XCTUnwrap(OFFDatabase.openBundled())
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
        XCTAssertThrowsError(try read { try $0.execute(sql: "DELETE FROM off_meta") })
    }

    func testHasMoreThanFiftyThousandCanadianProducts() throws {
        XCTAssertGreaterThan(try read { try Int.fetchOne($0, sql: "SELECT count(*) FROM off_product") } ?? 0, 50000)
        XCTAssertEqual(try off.meta()["country"], "en:canada")
        XCTAssertNotNil(try off.meta()["built_at"].flatMap(AboutView.builtDate))
    }

    func testBarcodeLookupMapsLikeALiveReply() throws {
        let product = try XCTUnwrap(try off.product(barcode: "0068100084245"))
        let draft = try XCTUnwrap(OFFMapper.draft(from: product, barcode: "0068100084245"))
        XCTAssertEqual(draft.name, "Smooth Peanut Butter")
        XCTAssertEqual(draft.brand, "Kraft")
        XCTAssertEqual(draft.basis, .g)
        XCTAssertEqual(draft.per100OrServing.kcal, 600)
        XCTAssertEqual(draft.portions, [PortionValue(label: "1 tbsp (15 g)", amount: 15)])
        XCTAssertNil(try off.product(barcode: "0000000000000"))
    }

    /// The offline copy keeps the values in g, as the export does;
    /// `OFFMapper` converts them like a live reply's.
    func testBarcodeLookupCarriesLabelNutrientsInAppUnits() throws {
        let product = try XCTUnwrap(try off.product(barcode: "0068100084245"))
        let values = try XCTUnwrap(OFFMapper.draft(from: product, barcode: "0068100084245")).per100OrServing
        XCTAssertEqual(try XCTUnwrap(values.sodium), 433.333, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(values.fibre), 6.667, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(values.calcium), 66.667, accuracy: 0.001)
    }

    func testSearchMatchesEveryWordAsAPrefix() async throws {
        let products = try await off.search("smooth peanut butt")
        XCTAssertFalse(products.isEmpty)
        for product in products {
            let text = [product.productName, product.brands].compactMap { $0 }.joined(separator: " ").lowercased()
            XCTAssertTrue(text.contains("peanut"), text)
        }
        XCTAssertLessThanOrEqual(products.count, 20)
        let none = try await off.search("  ")
        XCTAssertTrue(none.isEmpty)
    }
}
