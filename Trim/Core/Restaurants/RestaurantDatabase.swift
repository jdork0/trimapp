import Foundation
import GRDB

/// The bundled restaurant menus, opened read-only.
/// `tools/restaurants/build_restaurants.py` builds `restaurants.sqlite`
/// from the reviewed CSVs in `tools/restaurants/data/`.
final class RestaurantDatabase: Sendable {
    private let queue: DatabaseQueue

    /// Opens a restaurant file read-only. Used by `openBundled()` and by tests.
    init(path: String) throws {
        var configuration = Configuration()
        configuration.readonly = true
        queue = try DatabaseQueue(path: path, configuration: configuration)
    }

    /// The bundle's `restaurants.sqlite`, or nil when it is missing or can't
    /// be opened.
    static func openBundled(bundle: Bundle = .main) -> RestaurantDatabase? {
        guard let url = bundle.url(forResource: "restaurants", withExtension: "sqlite") else { return nil }
        return try? RestaurantDatabase(path: url.path(percentEncoded: false))
    }

    /// Items whose name, restaurant or category contain every word, as a
    /// prefix, best match first; a name match counts most. Words follow
    /// `CNFDatabase.matchExpression`. "harveys" finds "Harvey's".
    func search(_ query: String, limit: Int = 30) async throws -> [RestaurantItem] {
        guard let match = CNFDatabase.matchExpression(query) else { return [] }
        return try await queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT i.*, r.name AS restaurant FROM restaurant_search s
                    JOIN restaurant_item i ON i.id = s.rowid
                    JOIN restaurant r ON r.id = i.restaurant_id
                    WHERE restaurant_search MATCH ?
                    ORDER BY bm25(restaurant_search, 3.0, 1.0, 1.0), i.id
                    LIMIT ?
                    """,
                arguments: [match, limit]
            ).map(Self.item)
        }
    }

    /// Each item with the saved food that has its name and restaurant, so a
    /// saved one opens as saved instead of being saved twice.
    static func hits(_ items: [RestaurantItem], database: AppDatabase) -> [RestaurantHit] {
        items.map { RestaurantHit(item: $0, saved: try? database.food(name: $0.name, brand: $0.restaurant)) }
    }

    /// The restaurants, in the build's order.
    func restaurants() throws -> [RestaurantSource] {
        try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT name, source, edition FROM restaurant ORDER BY rowid").map {
                RestaurantSource(name: $0["name"], source: $0["source"], edition: $0["edition"])
            }
        }
    }

    /// `restaurant_meta` as a dictionary: `built_at`.
    func meta() throws -> [String: String] {
        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM restaurant_meta")
            return Dictionary(rows.map { ($0["key"], $0["value"]) }, uniquingKeysWith: { first, _ in first })
        }
    }

    private static func item(_ row: Row) -> RestaurantItem {
        RestaurantItem(
            id: row["id"], restaurant: row["restaurant"], category: row["category"], name: row["name"],
            servingGrams: row["serving_g"], kcal: row["kcal"], fat: row["fat_g"], saturatedFat: row["sat_fat_g"],
            transFat: row["trans_fat_g"], cholesterolMg: row["cholesterol_mg"], sodiumMg: row["sodium_mg"],
            carbs: row["carbs_g"], fiber: row["fiber_g"], sugars: row["sugars_g"], protein: row["protein_g"],
            calciumMg: row["calcium_mg"], potassiumMg: row["potassium_mg"], ironMg: row["iron_mg"],
            calciumDV: row["calcium_dv"], ironDV: row["iron_dv"], allergens: row["allergens"], note: row["note"])
    }
}
