import Combine
import Foundation
import GRDB
import GRDBQuery

/// The saved-food part of the add-food search.
struct SavedFoodSearch: Hashable, Sendable {
    /// Matching foods, ranked, without recipes, which `MealsListRequest`
    /// lists; or, for an empty query, the recent list.
    var foods: [SavedFoodUse]
    /// Every saved CNF food by its `cnf_id`, whether or not it matches.
    var savedByCNFID: [Int: SavedFoodUse]

    static let empty = SavedFoodSearch(foods: [], savedByCNFID: [:])
}

/// Observes the saved foods for a search query.
struct SavedFoodSearchRequest: ValueObservationQueryable {
    var query: String
    /// Limits the recent list to foods logged in this meal; nil lists every
    /// meal. A search always covers every saved food.
    var slot: Slot? = nil
    /// False leaves recipes out of the recent list, for picking a recipe's
    /// ingredients.
    var includesRecipes = true
    /// The time zone that turns `created_at` into a day for `lastUsed`.
    var timeZone: TimeZone = .current

    /// The most foods in the recent list.
    static let recentLimit = 20

    static var defaultValue: SavedFoodSearch { .empty }

    func fetch(_ db: Database) throws -> SavedFoodSearch {
        let uses = try SavedFoodUse.fetchAll(db, timeZone: timeZone)
        var savedByCNFID: [Int: SavedFoodUse] = [:]
        for use in uses {
            if let cnfID = use.use.food.cnfId {
                savedByCNFID[cnfID] = use.use
            }
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let foods: [SavedFoodUse]
        if trimmed.isEmpty {
            // A recipe with no ingredients isn't offered.
            let hidden = try Meal.recipeFoodIDs(db, onlyWithoutItems: includesRecipes)
            foods = try recent(db, uses: uses.filter { !hidden.contains($0.use.food.id!) })
        } else {
            let hidden = try Meal.recipeFoodIDs(db)
            foods = FoodRanking.sortSaved(
                uses.map(\.use).filter { !hidden.contains($0.food.id!) }.filter { FoodRanking.matches(name: $0.food.name, brand: $0.food.brand, query: trimmed) })
        }
        return SavedFoodSearch(foods: foods, savedByCNFID: savedByCNFID)
    }

    /// Newest `created_at` first, counting only entries in `slot` when it is
    /// set. Quick adds have no food, so never appear.
    private func recent(_ db: Database, uses: [SavedFoodUse.Usage]) throws -> [SavedFoodUse] {
        var usages = uses.filter { $0.lastCreatedAt != nil }
        if let slot {
            let rows = try Row.fetchAll(db, sql: """
                SELECT food_id, MAX(created_at) AS last_created_at, MAX(id) AS last_entry_id
                FROM log_entry
                WHERE food_id IS NOT NULL AND slot = ?
                GROUP BY food_id
                """, arguments: [slot.rawValue])
            var inSlot: [Int64: (lastCreatedAt: Double, lastEntryID: Int64)] = [:]
            for row in rows {
                inSlot[row["food_id"]] = (row["last_created_at"], row["last_entry_id"])
            }
            usages = usages.compactMap { usage in
                guard let id = usage.use.food.id, let last = inSlot[id] else { return nil }
                var usage = usage
                usage.lastCreatedAt = last.lastCreatedAt
                usage.lastEntryID = last.lastEntryID
                return usage
            }
        }
        return usages
            .sorted { ($0.lastCreatedAt!, $0.lastEntryID) > ($1.lastCreatedAt!, $1.lastEntryID) }
            .prefix(Self.recentLimit)
            .map(\.use)
    }
}

extension SavedFoodUse {
    /// A food with its newest entry, for ordering the recent list.
    struct Usage {
        var use: SavedFoodUse
        var lastCreatedAt: Double?
        var lastEntryID: Int64
    }

    /// Every food with its use count and newest entry, in one grouped query.
    /// `lastUsed` is the day of the newest `created_at` in `timeZone`.
    static func fetchAll(_ db: Database, timeZone: TimeZone) throws -> [Usage] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT food.*,
                   COUNT(log_entry.id) AS use_count,
                   MAX(log_entry.created_at) AS last_created_at,
                   COALESCE(MAX(log_entry.id), 0) AS last_entry_id
            FROM food
            LEFT JOIN log_entry ON log_entry.food_id = food.id
            GROUP BY food.id
            """)
        let calendar = Calendar.gregorian(timeZone: timeZone)
        return try rows.map { row in
            let lastCreatedAt: Double? = row["last_created_at"]
            let use = SavedFoodUse(
                food: try Food(row: row),
                lastUsed: lastCreatedAt.map {
                    LocalDate.today(calendar: calendar, now: Date(timeIntervalSince1970: $0))
                },
                useCount: row["use_count"])
            return Usage(use: use, lastCreatedAt: lastCreatedAt, lastEntryID: row["last_entry_id"])
        }
    }
}
