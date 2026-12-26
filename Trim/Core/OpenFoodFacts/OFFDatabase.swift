import Foundation
import GRDB

/// The bundled copy of the Open Food Facts products sold in Canada, opened
/// read-only. `tools/build_off.py` builds it from the Open Food Facts CSV
/// export. Rows come back as `OFFProduct`, so `OFFMapper` maps them exactly
/// as it maps a live reply.
final class OFFDatabase: Sendable {
    private let queue: DatabaseQueue

    /// Opens an offline Open Food Facts file read-only. Used by
    /// `openBundled()` and by tests.
    init(path: String) throws {
        var configuration = Configuration()
        configuration.readonly = true
        queue = try DatabaseQueue(path: path, configuration: configuration)
    }

    /// The bundle's `off.sqlite`, or nil when it is missing or can't be opened.
    static func openBundled(bundle: Bundle = .main) -> OFFDatabase? {
        guard let url = bundle.url(forResource: "off", withExtension: "sqlite") else { return nil }
        return try? OFFDatabase(path: url.path(percentEncoded: false))
    }

    /// Products whose name or brands contain every word, as a prefix, best
    /// match first. Words follow `CNFDatabase.matchExpression`.
    func search(_ query: String, limit: Int = 20) async throws -> [OFFProduct] {
        guard let match = CNFDatabase.matchExpression(query) else { return [] }
        return try await queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT p.* FROM off_search s
                    JOIN off_product p ON p.id = s.rowid
                    WHERE off_search MATCH ?
                    ORDER BY bm25(off_search, 2.0, 1.0)
                    LIMIT ?
                    """,
                arguments: [match, limit]
            ).map(Self.product)
        }
    }

    /// The product saved under a 13-digit barcode key.
    func product(barcode key: String) throws -> OFFProduct? {
        try queue.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM off_product WHERE barcode = ?", arguments: [key]).map(Self.product)
        }
    }

    /// `off_meta` as a dictionary: `country` and `built_at`.
    func meta() throws -> [String: String] {
        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM off_meta")
            return Dictionary(rows.map { ($0["key"], $0["value"]) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// `off_product` columns that hold the `NutrientField`s, in g as in
    /// the export, by `nutriments` key. A file built before they were added
    /// has none of them, and those values stay unknown.
    static let fieldColumns: [String: String] = [
        "saturated-fat_100g": "satfat_100", "trans-fat_100g": "transfat_100", "fiber_100g": "fiber_100",
        "sugars_100g": "sugars_100", "cholesterol_100g": "cholesterol_100", "sodium_100g": "sodium_100",
        "potassium_100g": "potassium_100", "calcium_100g": "calcium_100", "iron_100g": "iron_100",
        "vitamin-a_100g": "vita_100", "vitamin-d_100g": "vitd_100", "vitamin-c_100g": "vitc_100",
        "vitamin-b9_100g": "folate_100", "vitamin-b12_100g": "vitb12_100",
    ]

    /// A row in the shape of a live reply: the same field and nutriment names.
    private static func product(_ row: Row) -> OFFProduct {
        var nutriments: [String: Double?] = [
            "energy-kcal_100g": row["kcal_100"],
            "energy-kj_100g": row["kj_100"],
            "proteins_100g": row["protein_100"],
            "fat_100g": row["fat_100"],
            "carbohydrates_100g": row["carbs_100"],
        ]
        for (key, column) in fieldColumns where row.hasColumn(column) {
            nutriments[key] = row[column] as Double?
        }
        return OFFProduct(
            code: row["barcode"], productName: row["name"], brands: row["brands"],
            nutriments: nutriments.compactMapValues { $0 },
            servingSize: row["serving_size"], servingQuantity: row["serving_quantity"], quantity: row["quantity"])
    }
}
