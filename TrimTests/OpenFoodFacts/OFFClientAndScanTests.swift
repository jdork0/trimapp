import GRDB
import XCTest
@testable import Trim

// MARK: - Stubs

/// Answers every request with the current `reply`, after `delay`.
private final class StubProtocol: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status: Int
        var body: Data
        var delay: TimeInterval = 0
    }

    nonisolated(unsafe) static var reply = Reply(status: 200, body: Data())
    nonisolated(unsafe) static var requests: [URLRequest] = []
    private let lock = NSLock()
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        let reply = Self.reply
        DispatchQueue.global().asyncAfter(deadline: .now() + reply.delay) { [self] in
            guard !lock.withLock({ stopped }), let url = request.url else { return }
            let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        lock.withLock { stopped = true }
    }
}

/// An `OFFLookup` that returns `result` and records each code asked for,
/// and returns `searchResult` for every search.
private actor FakeLookup: OFFLookup {
    var result: OFFLookupResult
    var searchResult: OFFSearchResult
    private(set) var codes: [String] = []
    private(set) var searches: [String] = []

    init(_ result: OFFLookupResult, search: OFFSearchResult = .networkError) {
        self.result = result
        self.searchResult = search
    }

    func search(text: String) async -> OFFSearchResult {
        searches.append(text)
        return searchResult
    }

    func set(_ result: OFFLookupResult) {
        self.result = result
    }

    func product(code: String) async -> OFFLookupResult {
        codes.append(code)
        return result
    }
}

// MARK: - OFFClient

final class OFFClientTests: XCTestCase {
    private var client: OFFClient!

    override func setUp() {
        StubProtocol.requests = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        client = OFFClient(session: OFFClient.makeSession(configuration: configuration))
    }

    private func reply(_ status: Int, fixture: String, edit: ((inout [String: Any]) -> Void)? = nil) throws {
        var data = try OFFFixtures.data(fixture)
        if let edit {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            edit(&json)
            data = try JSONSerialization.data(withJSONObject: json)
        }
        StubProtocol.reply = .init(status: status, body: data)
    }

    private func isFound(_ result: OFFLookupResult) -> Bool {
        if case .found = result { true } else { false }
    }

    private func isNotFound(_ result: OFFLookupResult) -> Bool {
        if case .notFound = result { true } else { false }
    }

    private func isNetworkError(_ result: OFFLookupResult) -> Bool {
        if case .networkError = result { true } else { false }
    }

    func testHTTP404WithTheRealBodyIsNotFound() async throws {
        try reply(404, fixture: "not_found")
        let result = await client.product(code: "0099999999990")
        XCTAssertTrue(isNotFound(result), "\(result)")
    }

    func testFailureWithProductNotFoundIsNotFound() async throws {
        try reply(200, fixture: "not_found")
        let result = await client.product(code: "0099999999990")
        XCTAssertTrue(isNotFound(result), "\(result)")
    }

    func testErrorIDInMessageAloneIsEnough() async throws {
        try reply(200, fixture: "not_found") { $0["result"] = ["id": "something_else"] }
        let result = await client.product(code: "0099999999990")
        XCTAssertTrue(isNotFound(result), "\(result)")
    }

    func testSuccessWithAProductIsFound() async throws {
        try reply(200, fixture: "per100g")
        let result = await client.product(code: "0068100084245")
        guard case .found(let product) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(product.productName, "Smooth Peanut Butter")
    }

    func testSuccessWithWarningsIsFound() async throws {
        try reply(200, fixture: "per100g") { $0["status"] = "success_with_warnings" }
        let result = await client.product(code: "0068100084245")
        XCTAssertTrue(isFound(result), "\(result)")
    }

    func testFailureWithAnotherErrorIsANetworkError() async throws {
        try reply(200, fixture: "not_found") { json in
            json["result"] = ["id": "invalid_code"]
            json["errors"] = [["message": ["id": "invalid_code"]]]
        }
        let result = await client.product(code: "0099999999990")
        XCTAssertTrue(isNetworkError(result), "\(result)")
    }

    func testHTTP503IsANetworkError() async throws {
        StubProtocol.reply = .init(status: 503, body: Data("Service Unavailable".utf8))
        let result = await client.product(code: "0068100084245")
        XCTAssertTrue(isNetworkError(result), "\(result)")
    }

    func testUnreadableReplyIsANetworkError() async throws {
        StubProtocol.reply = .init(status: 200, body: Data("<html>".utf8))
        let result = await client.product(code: "0068100084245")
        XCTAssertTrue(isNetworkError(result), "\(result)")
    }

    func testSlowReplyIsANetworkErrorWithin4Point5Seconds() async throws {
        var slow = StubProtocol.Reply(status: 200, body: try OFFFixtures.data("per100g"))
        slow.delay = 5
        StubProtocol.reply = slow
        let start = ContinuousClock.now
        let result = await client.product(code: "0068100084245")
        XCTAssertTrue(isNetworkError(result), "\(result)")
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(4500))
    }

    func testRequestUsesV3PathFieldsAndUserAgent() async throws {
        try reply(200, fixture: "per100g")
        _ = await client.product(code: "0068100084245")
        let request = try XCTUnwrap(StubProtocol.requests.last)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "world.openfoodfacts.org")
        XCTAssertEqual(url.path, "/api/v3/product/0068100084245")
        let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "fields" }?.value
        XCTAssertEqual(
            fields,
            "code,product_name,brands,nutriments,serving_size,serving_quantity,quantity,product_quantity_unit,serving_quantity_unit")
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Trim/1.1.0 (+https://github.com/jdork0/trimapp)")
    }

    // MARK: Search

    func testSearchRequestIsFullTextLimitedToCanada() async throws {
        StubProtocol.reply = .init(status: 200, body: Data(#"{"products":[]}"#.utf8))
        _ = await client.search(text: "granola bar")
        let request = try XCTUnwrap(StubProtocol.requests.last)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "world.openfoodfacts.org")
        XCTAssertEqual(url.path, "/cgi/search.pl")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
        XCTAssertEqual(query["search_terms"], "granola bar")
        XCTAssertEqual(query["tagtype_0"], "countries")
        XCTAssertEqual(query["tag_contains_0"], "contains")
        XCTAssertEqual(query["tag_0"], "en:canada")
        XCTAssertEqual(query["json"], "1")
        XCTAssertEqual(query["page_size"], "20")
        XCTAssertEqual(query["fields"], OFFClient.fields.joined(separator: ","))
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Trim/1.1.0 (+https://github.com/jdork0/trimapp)")
    }

    func testSearchReplyIsReadWithTheProductDecoder() async throws {
        let product = try XCTUnwrap(
            JSONSerialization.jsonObject(with: OFFFixtures.data("per100g")) as? [String: Any])["product"]!
        StubProtocol.reply = .init(
            status: 200, body: try JSONSerialization.data(withJSONObject: ["count": 1, "products": [product]]))
        let result = await client.search(text: "peanut butter")
        guard case .found(let products) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(products.map(\.productName), ["Smooth Peanut Butter"])
    }

    func testSearchStatusMapping() {
        let empty = Data(#"{"products":[]}"#.utf8)
        for status in [429, 503] {
            guard case .busy = OFFClient.mapSearch(status: status, data: empty) else {
                return XCTFail("\(status) should be busy")
            }
        }
        guard case .networkError = OFFClient.mapSearch(status: 500, data: empty) else { return XCTFail("500") }
        guard case .networkError = OFFClient.mapSearch(status: 200, data: Data("<html>".utf8)) else {
            return XCTFail("unreadable")
        }
        guard case .found(let none) = OFFClient.mapSearch(status: 200, data: empty), none.isEmpty else {
            return XCTFail("empty")
        }
    }
}

// MARK: - ScanLookup

final class ScanLookupTests: XCTestCase {
    private var db: AppDatabase!
    private let key = "0068100084245"

    override func setUpWithError() throws {
        db = try AppDatabase.inMemory()
    }

    private func savePeanutButter() throws -> Food {
        try db.saveFood(
            FoodDraft(
                name: "PB", brand: nil, source: .manual, barcode: key, cnfID: nil, basis: .serving,
                servingLabel: "1 tbsp", per100OrServing: Nutrients(kcal: 90, protein: 3, fat: 8, carbs: 3)),
            id: nil)
    }

    func testLocalHitMakesNoNetworkCall() async throws {
        let saved = try savePeanutButter()
        let fake = FakeLookup(.networkError)
        // Typed as 12 digits; saved under the 13-digit key.
        let outcome = await ScanLookup(database: db, lookup: fake).resolve(raw: "068100084245", symbology: nil)
        guard case .saved(let food) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(food.id, saved.id)
        let codes = await fake.codes
        XCTAssertEqual(codes, [])
    }

    func testInStoreMakesNoNetworkCall() async {
        let fake = FakeLookup(.networkError)
        let outcome = await ScanLookup(database: db, lookup: fake).resolve(raw: "2012345678903", symbology: .ean13)
        guard case .inStore = outcome else { return XCTFail("\(outcome)") }
        let codes = await fake.codes
        XCTAssertEqual(codes, [])
    }

    func testInvalidMakesNoNetworkCall() async {
        let fake = FakeLookup(.networkError)
        let outcome = await ScanLookup(database: db, lookup: fake).resolve(raw: "6810008424", symbology: nil)
        guard case .invalid = outcome else { return XCTFail("\(outcome)") }
        let codes = await fake.codes
        XCTAssertEqual(codes, [])
    }

    func testFoundProductBecomesADraftWithTheKey() async throws {
        let fake = FakeLookup(.found(try OFFFixtures.product("per100g")))
        let outcome = await ScanLookup(database: db, lookup: fake).resolve(raw: "0068100084245", symbology: .ean13)
        guard case .newProduct(let draft) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(draft.barcode, key)
        XCTAssertEqual(draft.name, "Smooth Peanut Butter")
        let codes = await fake.codes
        XCTAssertEqual(codes, [key])
    }

    func testNotFoundKeepsTheBarcode() async {
        let outcome = await ScanLookup(database: db, lookup: FakeLookup(.notFound))
            .resolve(raw: key, symbology: .ean13)
        guard case .notFound(let barcode, let name, let brand) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(barcode, key)
        XCTAssertNil(name)
        XCTAssertNil(brand)
    }

    func testProductWithoutEnergyIsNotFoundWithNameAndBrand() async throws {
        let fake = FakeLookup(.found(try OFFFixtures.product("no_energy")))
        let outcome = await ScanLookup(database: db, lookup: fake).resolve(raw: key, symbology: .ean13)
        guard case .notFound(let barcode, let name, let brand) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(barcode, key)
        XCTAssertEqual(name, "Superclub sandwich")
        XCTAssertEqual(brand, "POM")
    }

    func testRetryAfterNetworkErrorAsksAgain() async throws {
        let fake = FakeLookup(.networkError)
        let lookup = ScanLookup(database: db, lookup: fake)
        let first = await lookup.resolve(raw: key, symbology: .ean13)
        guard case .networkError(let barcode) = first else { return XCTFail("\(first)") }
        XCTAssertEqual(barcode, key)

        await fake.set(.found(try OFFFixtures.product("per100g")))
        let second = await lookup.resolve(raw: key, symbology: .ean13)
        guard case .newProduct = second else { return XCTFail("\(second)") }
        let codes = await fake.codes
        XCTAssertEqual(codes, [key, key])
    }

    func testRefreshAsksForTheSavedKeyAndLeavesTheDatabaseAlone() async throws {
        let saved = try savePeanutButter()
        let fake = FakeLookup(.found(try OFFFixtures.product("per100g")))
        let outcome = await ScanLookup(database: db, lookup: fake).refresh(key: key)
        guard case .found(let draft) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(draft.per100OrServing.kcal, 600)
        let codes = await fake.codes
        XCTAssertEqual(codes, [key], "asked the network even though the food is saved")
        let stored = try XCTUnwrap(try db.food(barcode: key))
        XCTAssertEqual(stored, saved)
    }

    func testSearchNormalizesSkipsAndMarksSavedFoods() async throws {
        let saved = try savePeanutButter()
        func product(_ code: String, _ name: String, kcal: Double?) -> OFFProduct {
            OFFProduct(code: code, productName: name, brands: "Brand, Other", nutriments: kcal.map { ["energy-kcal_100g": $0] } ?? [:])
        }
        let fake = FakeLookup(.networkError, search: .found([
            product("068100084245", "Peanut butter", kcal: 600), // saved, typed as 12 digits
            product("4006381333931", "Oat bar", kcal: 400),
            product("4006381333931", "Oat bar again", kcal: 400), // same key
            product("5901234123457", "No energy", kcal: nil),
            product("0062111000140", "  ", kcal: 100), // no name
            product("2012345678903", "In-store label", kcal: 100),
            product("123", "Not a barcode", kcal: 100),
        ]))

        let outcome = await ScanLookup(database: db, lookup: fake).search(text: "bar")
        guard case .found(let hits) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(hits.map(\.id), [key, "4006381333931"])
        guard case .saved(let food) = hits[0] else { return XCTFail("\(hits[0])") }
        XCTAssertEqual(food.id, saved.id)
        guard case .new(let draft) = hits[1] else { return XCTFail("\(hits[1])") }
        XCTAssertEqual(draft.name, "Oat bar")
        XCTAssertEqual(draft.brand, "Brand")
        XCTAssertEqual(draft.source, .off)
        XCTAssertEqual(draft.per100OrServing.kcal, 400)
        let searches = await fake.searches
        XCTAssertEqual(searches, ["bar"])
    }

    func testSearchPassesOnBusyAndNetworkError() async {
        let busy = await ScanLookup(database: db, lookup: FakeLookup(.networkError, search: .busy)).search(text: "x")
        guard case .busy = busy else { return XCTFail("\(busy)") }
        let offline = await ScanLookup(database: db, lookup: FakeLookup(.networkError)).search(text: "x")
        guard case .networkError = offline else { return XCTFail("\(offline)") }
    }

    // MARK: Offline copy

    /// A small offline file in the shape `tools/build_off.py` writes.
    private func offline(_ products: [(barcode: String, name: String, kcal: Double)]) throws -> OFFDatabase {
        let path = FileManager.default.temporaryDirectory
            .appending(path: "off-\(UUID().uuidString).sqlite").path(percentEncoded: false)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        let queue = try DatabaseQueue(path: path)
        try queue.write { db in
            try db.execute(sql: """
                CREATE TABLE off_product(
                    id INTEGER PRIMARY KEY, barcode TEXT NOT NULL UNIQUE, name TEXT NOT NULL, brands TEXT,
                    quantity TEXT, serving_size TEXT, serving_quantity REAL, kcal_100 REAL, kj_100 REAL,
                    protein_100 REAL, fat_100 REAL, carbs_100 REAL);
                CREATE VIRTUAL TABLE off_search USING fts5(
                    name, brands, content = 'off_product', content_rowid = 'id',
                    tokenize = 'unicode61 remove_diacritics 2');
                CREATE TABLE off_meta(key TEXT PRIMARY KEY, value TEXT);
                """)
            for product in products {
                try db.execute(
                    sql: "INSERT INTO off_product(barcode, name, brands, kcal_100, protein_100) VALUES (?, ?, 'Brand', ?, 1)",
                    arguments: [product.barcode, product.name, product.kcal])
            }
            try db.execute(sql: "INSERT INTO off_search(off_search) VALUES ('rebuild')")
        }
        try queue.close()
        return try OFFDatabase(path: path)
    }

    func testScanUsesTheOfflineCopyWithoutANetworkCall() async throws {
        let fake = FakeLookup(.networkError)
        let copy = try offline([(key, "Peanut butter", 600)])
        let outcome = await ScanLookup(database: db, lookup: fake, offline: copy).resolve(raw: "068100084245", symbology: nil)
        guard case .newProduct(let draft) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(draft.barcode, key)
        XCTAssertEqual(draft.name, "Peanut butter")
        XCTAssertEqual(draft.source, .off)
        let codes = await fake.codes
        XCTAssertEqual(codes, [])
    }

    func testScanFallsBackToTheNetworkAndPrefersASavedFood() async throws {
        let copy = try offline([("4006381333931", "Oat bar", 400)])
        let fake = FakeLookup(.found(try OFFFixtures.product("per100g")))
        let outcome = await ScanLookup(database: db, lookup: fake, offline: copy).resolve(raw: key, symbology: .ean13)
        guard case .newProduct(let draft) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(draft.name, "Smooth Peanut Butter")
        let codes = await fake.codes
        XCTAssertEqual(codes, [key])

        let saved = try savePeanutButter()
        let withCopy = ScanLookup(database: db, lookup: fake, offline: try offline([(key, "Peanut butter", 600)]))
        guard case .saved(let food) = await withCopy.resolve(raw: key, symbology: .ean13) else { return XCTFail() }
        XCTAssertEqual(food.id, saved.id)
    }

    func testOfflineSearchMarksSavedFoods() async throws {
        let saved = try savePeanutButter()
        let copy = try offline([(key, "Peanut butter", 600), ("4006381333931", "Peanut bar", 400), ("4006381333948", "Oat bar", 400)])
        let lookup = ScanLookup(database: db, lookup: FakeLookup(.networkError), offline: copy)

        let hits = await lookup.searchOffline(text: "peanut")
        XCTAssertEqual(Set(hits.map(\.id)), [key, "4006381333931"])
        XCTAssertTrue(hits.contains(.saved(saved)))
        let none = await ScanLookup(database: db, lookup: FakeLookup(.networkError)).searchOffline(text: "peanut")
        XCTAssertEqual(none, [])
    }

    func testRefreshOutcomes() async throws {
        let noEnergy = await ScanLookup(database: db, lookup: FakeLookup(.found(try OFFFixtures.product("no_energy"))))
            .refresh(key: key)
        guard case .notFound = noEnergy else { return XCTFail("\(noEnergy)") }
        let missing = await ScanLookup(database: db, lookup: FakeLookup(.notFound)).refresh(key: key)
        guard case .notFound = missing else { return XCTFail("\(missing)") }
        let offline = await ScanLookup(database: db, lookup: FakeLookup(.networkError)).refresh(key: key)
        guard case .networkError = offline else { return XCTFail("\(offline)") }
    }
}
