import Combine
import Foundation
import GRDB
import GRDBQuery

/// A saved food and its portions in `sort_order`.
struct FoodDetail: Hashable, Sendable {
    var food: Food
    var portions: [Portion]

    var portionValues: [PortionValue] { portions.map(\.value) }
}

/// Observes one saved food. The value is nil before the first fetch and
/// after the food is deleted.
struct FoodDetailRequest: ValueObservationQueryable {
    var foodID: Int64

    static var defaultValue: FoodDetail? { nil }

    func fetch(_ db: Database) throws -> FoodDetail? {
        guard let food = try Food.fetchOne(db, key: foodID) else { return nil }
        let portions = try Portion
            .filter(Column("food_id") == foodID)
            .order(Column("sort_order"), Column("id"))
            .fetchAll(db)
        return FoodDetail(food: food, portions: portions)
    }
}
