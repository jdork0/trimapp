import Combine
import Foundation
import GRDB
import GRDBQuery

/// An entry or a drink of a slot. They are in separate tables, so an entry
/// and a drink can have the same row id.
enum SlotItemID: Hashable, Sendable {
    case entry(Int64)
    case drink(Int64)
}

/// The entries and drinks of one slot, for the copy-slot preview.
struct SlotPreview: Hashable, Sendable {
    var entries: [LogEntry]
    var drinks: [DrinkEntry]

    static let empty = SlotPreview(entries: [], drinks: [])

    var totalKcal: Double {
        entries.reduce(0) { $0 + $1.totals.kcal } + drinks.reduce(0) { $0 + $1.kcal }
    }

    var itemIDs: Set<SlotItemID> {
        Set(entries.map(\.slotItemID) + drinks.map(\.slotItemID))
    }

    /// The preview without the given items. Ids that aren't in it are ignored.
    func excluding(_ items: Set<SlotItemID>) -> SlotPreview {
        SlotPreview(
            entries: entries.filter { !items.contains($0.slotItemID) },
            drinks: drinks.filter { !items.contains($0.slotItemID) })
    }
}

extension LogEntry {
    /// For a saved entry: one read from the database.
    var slotItemID: SlotItemID { .entry(id!) }
}

extension DrinkEntry {
    /// For a saved drink: one read from the database.
    var slotItemID: SlotItemID { .drink(id!) }
}

struct SlotPreviewRequest: ValueObservationQueryable {
    var date: LocalDate
    var slot: Slot

    static var defaultValue: SlotPreview { .empty }

    func fetch(_ db: Database) throws -> SlotPreview {
        let inSlot = Column("date") == date && Column("slot") == slot.rawValue
        let entries = try LogEntry.filter(inSlot).order(Column("created_at"), Column("id")).fetchAll(db)
        let drinks = try DrinkEntry.filter(inSlot).order(Column("created_at"), Column("id")).fetchAll(db)
        return SlotPreview(entries: entries, drinks: drinks)
    }
}
