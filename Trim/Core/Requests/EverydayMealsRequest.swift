import Combine
import Foundation
import GRDB
import GRDBQuery

/// A visible meal slot and its everyday list, nil until it has had one.
struct EverydayMeal: Hashable, Identifiable, Sendable {
    var slot: MealSlot
    var detail: MealDetail?

    var id: Slot { slot.slot }
    var items: [MealItemDetail] { detail?.items ?? [] }
    var fillsMissedDays: Bool { detail?.meal.fillsMissedDays ?? false }
}

/// Observes the everyday lists of the visible meal slots, in slot order.
struct EverydayMealsRequest: ValueObservationQueryable {
    static var defaultValue: [EverydayMeal] { [] }

    func fetch(_ db: Database) throws -> [EverydayMeal] {
        try MealSlots.fetch(db).visible.map { slot in
            let meal = try Meal.filter(Column("everyday_slot") == slot.slot.rawValue).fetchOne(db)
            return EverydayMeal(slot: slot, detail: try meal.map { try MealDetail.fetch(db, meal: $0) })
        }
    }
}
