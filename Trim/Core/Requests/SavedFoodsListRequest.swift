import Combine
import Foundation
import GRDB
import GRDBQuery

/// The saved foods in one of the Foods tab's lists that match the query
/// (all of them when it is empty), with their use counts. Recipes are
/// listed by `MealsListRequest`, so the food form never edits their linked
/// foods.
struct SavedFoodsListRequest: ValueObservationQueryable {
    enum Scope: Hashable, Sendable {
        /// Listed foods, by name: the Foods tab's own list.
        case listed
        /// Unlisted foods, those saved from a search, scan or restaurant
        /// menu, on the "Logged foods" screen: the newest entry first, then
        /// foods never logged, by name.
        case logged
        /// Every saved food, by name: the Foods tab while searching.
        case all
    }

    var query: String
    var scope: Scope
    var timeZone: TimeZone = .current

    static var defaultValue: [SavedFoodUse] { [] }

    func fetch(_ db: Database) throws -> [SavedFoodUse] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let recipeFoodIDs = try Meal.recipeFoodIDs(db)
        let usages = try SavedFoodUse.fetchAll(db, timeZone: timeZone)
            .filter { !recipeFoodIDs.contains($0.use.food.id!) }
            .filter { FoodRanking.matches(name: $0.use.food.name, brand: $0.use.food.brand, query: trimmed) }
        switch scope {
        case .listed:
            return Self.byName(usages.map(\.use).filter(\.food.listed))
        case .all:
            return Self.byName(usages.map(\.use))
        case .logged:
            let unlisted = usages.filter { !$0.use.food.listed }
            let logged = unlisted
                .filter { $0.lastCreatedAt != nil }
                .sorted { ($0.lastCreatedAt!, $0.lastEntryID) > ($1.lastCreatedAt!, $1.lastEntryID) }
                .map(\.use)
            return logged + Self.byName(unlisted.filter { $0.lastCreatedAt == nil }.map(\.use))
        }
    }

    private static func byName(_ uses: [SavedFoodUse]) -> [SavedFoodUse] {
        uses.sorted { $0.food.name.localizedStandardCompare($1.food.name) == .orderedAscending }
    }
}
