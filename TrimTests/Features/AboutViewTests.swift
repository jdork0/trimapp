import XCTest
@testable import Trim

final class AboutViewTests: XCTestCase {
    func testVersionComesFromTheBundle() {
        let version = AboutView.version(bundle: .main)
        XCTAssertNotEqual(version, "Unknown")
        XCTAssertTrue(version.hasSuffix(")"), version)
    }

    func testBuiltDateIsReadable() {
        XCTAssertNotNil(AboutView.builtDate("2026-12-08"))
        XCTAssertNil(AboutView.builtDate("not a date"))
    }

    /// The edition and build date shown come from the bundled file.
    func testBundledCNFHasEditionAndBuildDate() throws {
        let cnf = try XCTUnwrap(CNFDatabase.openBundled())
        let meta = try cnf.meta()
        XCTAssertEqual(meta["edition"], "CNF 2026")
        XCTAssertNotNil(meta["built_at"].flatMap(AboutView.builtDate))
    }

    func testLicenceLinksUseHTTPS() {
        for url in [AboutView.openGovernmentLicence, AboutView.cnfDataset, AboutView.odbl, AboutView.openFoodFacts,
                    AboutView.sourceCode, AboutView.issues, AboutView.offlineCopy] + NutrientTarget.sources.map(\.url)
            + CalorieSuggestion.sources.map(\.url) + LicencesView.libraries.map(\.url) {
            XCTAssertEqual(url.scheme, "https", url.absoluteString)
        }
    }
}
