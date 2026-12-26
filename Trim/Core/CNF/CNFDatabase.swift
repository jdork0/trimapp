import Foundation
import GRDB

/// The bundled Canadian Nutrient File, opened read-only. Until M2 bundles
/// `cnf.sqlite`, `openBundled()` returns nil and the app hides CNF search.
final class CNFDatabase: Sendable {
    private let queue: DatabaseQueue

    /// Opens a CNF file read-only. Used by `openBundled()` and by tests.
    init(path: String) throws {
        var configuration = Configuration()
        configuration.readonly = true
        queue = try DatabaseQueue(path: path, configuration: configuration)
    }

    /// The bundle's `cnf.sqlite`, or nil when it is missing or can't be opened.
    static func openBundled(bundle: Bundle = .main) -> CNFDatabase? {
        guard let url = bundle.url(forResource: "cnf", withExtension: "sqlite") else { return nil }
        return try? CNFDatabase(path: url.path(percentEncoded: false))
    }

    /// Full-text search over food names and alias terms. Every word must
    /// match, as a prefix. Results are deduplicated, then ranked by
    /// `FoodRanking.rankCNF`. Saved foods are included; `FoodRanking.merge`
    /// moves them into the saved group.
    func search(_ query: String, limit: Int = 100) async throws -> [CNFFood] {
        guard let match = Self.matchExpression(query) else { return [] }
        let wholeQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = try await queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT f.*, s.kind, s.text
                    FROM cnf_search s
                    JOIN cnf_food f ON f.id = s.food_id
                    WHERE cnf_search MATCH ?
                    ORDER BY bm25(cnf_search)
                    LIMIT ?
                    """,
                arguments: [match, limit])
            var foods: [CNFFood] = []
            var indexByID: [Int: Int] = [:]
            for row in rows {
                let id: Int = row["id"]
                let isAliasHit = (row["kind"] as String) == "alias"
                    && (row["text"] as String).caseInsensitiveCompare(wholeQuery) == .orderedSame
                if let index = indexByID[id] {
                    foods[index].viaAlias = foods[index].viaAlias || isAliasHit
                } else {
                    indexByID[id] = foods.count
                    foods.append(CNFFood(
                        id: id, name: row["name"],
                        per100g: Self.nutrients(row),
                        viaAlias: isAliasHit))
                }
            }
            return foods
        }
        return FoodRanking.rankCNF(results: found, query: query)
    }

    /// One food by its CNF code, for filling in past entries. Nil when this
    /// edition doesn't have it.
    func food(id: Int) throws -> CNFFood? {
        try queue.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM cnf_food WHERE id = ?", arguments: [id]).map {
                CNFFood(id: $0["id"], name: $0["name"], per100g: Self.nutrients($0))
            }
        }
    }

    /// A `cnf_food` row's values. CNF uses the app's units, so nothing is
    /// converted.
    private static func nutrients(_ row: Row) -> Nutrients {
        var values = Nutrients(kcal: row["kcal"], protein: row["protein"], fat: row["fat"], carbs: row["carbs"])
        for field in NutrientField.allCases {
            values[keyPath: field.keyPath] = row[field.rawValue]
        }
        return values
    }

    /// The food's household measures, in the order the build script wrote
    /// them (CSV order).
    func measures(foodID: Int) throws -> [CNFMeasure] {
        try queue.read { db in
            try Row.fetchAll(
                db, sql: "SELECT label, grams FROM cnf_measure WHERE food_id = ? ORDER BY rowid",
                arguments: [foodID]
            ).map { CNFMeasure(label: $0["label"], grams: $0["grams"]) }
        }
    }

    /// `cnf_meta` as a dictionary: `edition` and `built_at`.
    func meta() throws -> [String: String] {
        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM cnf_meta")
            return Dictionary(rows.map { ($0["key"], $0["value"]) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// The FTS5 expression for a query: each word that has a letter or digit
    /// becomes `"word"*` with any `"` doubled, joined with spaces (AND).
    /// Nil when no word is left.
    static func matchExpression(_ query: String) -> String? {
        let terms = query
            .split(whereSeparator: \.isWhitespace)
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
            .map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"*" }
        return terms.isEmpty ? nil : terms.joined(separator: " ")
    }
}
