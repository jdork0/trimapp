import Combine
import Foundation
import GRDB
import GRDBQuery

/// The entries and drinks of one slot, for the copy-slot preview.
struct SlotPreview: Hashable, Sendable {
    var entries: [LogEntry]
    var drinks: [DrinkEntry]
    var totalKcal: Double

    static let empty = SlotPreview(entries: [], drinks: [], totalKcal: 0)
}

struct SlotPreviewRequest: ValueObservationQueryable {
    var date: LocalDate
    var slot: Slot

    static var defaultValue: SlotPreview { .empty }

    func fetch(_ db: Database) throws -> SlotPreview {
        let inSlot = Column("date") == date && Column("slot") == slot.rawValue
        let entries = try LogEntry.filter(inSlot).order(Column("created_at"), Column("id")).fetchAll(db)
        let drinks = try DrinkEntry.filter(inSlot).order(Column("created_at"), Column("id")).fetchAll(db)
        return SlotPreview(
            entries: entries, drinks: drinks,
            totalKcal: entries.reduce(0) { $0 + $1.totals.kcal } + drinks.reduce(0) { $0 + $1.kcal })
    }
}
