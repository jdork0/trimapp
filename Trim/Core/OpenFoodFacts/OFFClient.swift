import Foundation

enum OFFLookupResult: Sendable {
    case found(OFFProduct)
    case notFound
    /// Temporary: timeout, no connection, 5xx, an unexpected failure, or a
    /// reply that can't be read. The user can retry.
    case networkError
}

enum OFFSearchResult: Sendable {
    /// Possibly empty.
    case found([OFFProduct])
    /// HTTP 429 or 503: over the search rate limit, or the server is busy.
    case busy
    /// Timeout, no connection, another error status, or a reply that can't
    /// be read.
    case networkError
}

/// Looks up one barcode, or searches by name, on Open Food Facts. Tests
/// pass a fake.
protocol OFFLookup: Sendable {
    func product(code: String) async -> OFFLookupResult
    func search(text: String) async -> OFFSearchResult
}

/// The Open Food Facts API v3 product endpoint, and the v1 full-text search
/// (the only one that matches on names). Only the barcode or the typed text
/// is sent. The User-Agent says which app is asking and where to reach its
/// author, as Open Food Facts asks; nothing in it is about the user.
struct OFFClient: OFFLookup {
    static let userAgent = "Trim/1.1.0 (+https://github.com/jdork0/trimapp)"
    static let fields = [
        "code", "product_name", "brands", "nutriments", "serving_size", "serving_quantity",
        "quantity", "product_quantity_unit", "serving_quantity_unit",
    ]

    /// The most products one search returns.
    static let searchPageSize = 20

    let session: URLSession
    /// The limit for a whole barcode lookup.
    let timeout: Duration
    /// The limit for a whole search, which is slower than a lookup.
    let searchTimeout: Duration

    init(session: URLSession, timeout: Duration = .seconds(4), searchTimeout: Duration = .seconds(8)) {
        self.session = session
        self.timeout = timeout
        self.searchTimeout = searchTimeout
    }

    static let live = OFFClient(session: makeSession())

    /// A session that gives up after 8 seconds, the search limit, and
    /// doesn't wait for a connection. Lookups stop sooner, at `timeout`.
    static func makeSession(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 8
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent]
        return URLSession(configuration: configuration)
    }

    static func url(code: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "world.openfoodfacts.org"
        components.path = "/api/v3/product/\(code)"
        components.queryItems = [URLQueryItem(name: "fields", value: fields.joined(separator: ","))]
        return components.url!
    }

    /// Full-text search of products sold in Canada.
    static func searchURL(text: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "world.openfoodfacts.org"
        components.path = "/cgi/search.pl"
        components.queryItems = [
            URLQueryItem(name: "search_terms", value: text),
            URLQueryItem(name: "tagtype_0", value: "countries"),
            URLQueryItem(name: "tag_contains_0", value: "contains"),
            URLQueryItem(name: "tag_0", value: "en:canada"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: String(searchPageSize)),
            URLQueryItem(name: "fields", value: fields.joined(separator: ",")),
        ]
        return components.url!
    }

    /// Races the request against `timeout`, so the limit doesn't depend on
    /// `URLSession` honouring its resource timeout.
    func product(code: String) async -> OFFLookupResult {
        let session = session
        let url = Self.url(code: code)
        return await Self.race(timeout, fallback: .networkError) {
            guard let (status, data) = await Self.fetch(url, session: session) else { return .networkError }
            return Self.map(status: status, data: data)
        }
    }

    /// Like `product(code:)`, with `searchTimeout`.
    func search(text: String) async -> OFFSearchResult {
        let session = session
        let url = Self.searchURL(text: text)
        return await Self.race(searchTimeout, fallback: .networkError) {
            guard let (status, data) = await Self.fetch(url, session: session) else { return .networkError }
            return Self.mapSearch(status: status, data: data)
        }
    }

    private static func race<T: Sendable>(
        _ timeout: Duration, fallback: T, _ work: @escaping @Sendable @concurrent () async -> T
    ) async -> T {
        await withTaskGroup(of: T.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return fallback
            }
            let first = await group.next() ?? fallback
            group.cancelAll()
            return first
        }
    }

    /// The status and body, or nil when no HTTP reply arrived.
    private static func fetch(_ url: URL, session: URLSession) async -> (Int, Data)? {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse
        else { return nil }
        return (http.statusCode, data)
    }

    /// The search reply mapping, separate so tests can check it directly.
    static func mapSearch(status: Int, data: Data) -> OFFSearchResult {
        if status == 429 || status == 503 {
            return .busy
        }
        guard status == 200, let reply = try? JSONDecoder().decode(OFFSearchResponse.self, from: data) else {
            return .networkError
        }
        return .found(reply.products)
    }

    /// The reply mapping, separate so tests can check it directly.
    static func map(status: Int, data: Data) -> OFFLookupResult {
        if status == 404 {
            return .notFound
        }
        guard let reply = try? JSONDecoder().decode(OFFResponse.self, from: data) else {
            return .networkError
        }
        if status == 200, reply.status?.hasPrefix("success") == true, let product = reply.product {
            return .found(product)
        }
        if reply.status == "failure", reply.problemIDs.contains("product_not_found") {
            return .notFound
        }
        return .networkError
    }
}
