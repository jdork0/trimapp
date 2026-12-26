import Combine
import Foundation
import GRDB
import GRDBQuery

/// Observes the meal slots, for pickers and titles outside the Day screen.
struct MealSlotsRequest: ValueObservationQueryable {
    static var defaultValue: MealSlots { .defaults }

    func fetch(_ db: Database) throws -> MealSlots {
        try MealSlots.fetch(db)
    }
}
