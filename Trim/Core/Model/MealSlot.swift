import Foundation
import GRDB

/// One meal slot (`meal_slot` table). A hidden slot was removed by the user
/// while it still had entries: it takes no new entries, and shows only on
/// days that have entries in it.
struct MealSlot: Codable, Hashable, Identifiable, Sendable {
    var slot: Slot
    var name: String
    var sortOrder: Int
    var hidden: Bool

    var id: Slot { slot }

    enum CodingKeys: String, CodingKey {
        case slot = "key"
        case name, sortOrder, hidden
    }
}

extension MealSlot: FetchableRecord, PersistableRecord {
    static let databaseTableName = "meal_slot"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase
}

/// Every meal slot, in display order: by `sort_order`, then key.
struct MealSlots: Hashable, Sendable {
    var all: [MealSlot]

    /// The four built-in slots, as a fresh database has them. Used before
    /// the first fetch.
    static let defaults = MealSlots(all: [
        MealSlot(slot: .breakfast, name: "Breakfast", sortOrder: 0, hidden: false),
        MealSlot(slot: .lunch, name: "Lunch", sortOrder: 1, hidden: false),
        MealSlot(slot: .dinner, name: "Dinner", sortOrder: 2, hidden: false),
        MealSlot(slot: .snacks, name: "Snacks", sortOrder: 3, hidden: false),
    ])

    var visible: [MealSlot] { all.filter { !$0.hidden } }
    var hidden: [MealSlot] { all.filter(\.hidden) }

    func slot(_ slot: Slot) -> MealSlot? {
        all.first { $0.slot == slot }
    }

    /// The slot's name. A key that isn't in the table (which the foreign
    /// key prevents) shows as itself rather than crashing.
    func name(of slot: Slot) -> String {
        self.slot(slot)?.name ?? slot.rawValue
    }

    /// The slots a day shows: every visible slot, plus each hidden slot
    /// in `used` (the slots that have an entry or a drink that day), in
    /// display order. Any key in `used` that isn't in the table comes last,
    /// sorted by key, so every counted entry and drink is listed.
    func daySlots(used: Set<Slot>) -> [MealSlot] {
        let known = all.filter { !$0.hidden || used.contains($0.slot) }
        let unknown = used
            .filter { slot($0) == nil }
            .sorted { $0.rawValue < $1.rawValue }
            .map { MealSlot(slot: $0, name: $0.rawValue, sortOrder: Int.max, hidden: true) }
        return known + unknown
    }

    /// The choices of the meal picker in the edit sheets: the visible
    /// slots, plus `kept` (the entry's or drink's slot when the sheet
    /// opened) when it is hidden, so it stays selectable after another slot
    /// is picked. Nil keeps nothing extra.
    func pickerChoices(keeping kept: Slot?) -> [MealSlot] {
        all.filter { !$0.hidden || $0.slot == kept }
    }

    /// The choices of the Copy sheet's source picker: the source day's
    /// slots (`daySlots`, with `used` the slots that have an entry or a
    /// drink that day), plus the current selection when it isn't one of
    /// them, so the picker always has a valid selection.
    func copySourceChoices(used: Set<Slot>, selection: Slot) -> [MealSlot] {
        var choices = daySlots(used: used)
        if !choices.contains(where: { $0.slot == selection }) {
            choices.append(slot(selection)
                ?? MealSlot(slot: selection, name: name(of: selection), sortOrder: Int.max, hidden: true))
        }
        return choices
    }

    /// The slot to start a picker with at an hour of the day (0–23). The
    /// four built-in slots keep their usual hours while they're visible.
    /// Otherwise it is the first visible slot.
    func suggested(hour: Int) -> Slot? {
        let usual: Slot = switch hour {
        case 4..<11: .breakfast
        case 11..<16: .lunch
        case 16..<21: .dinner
        default: .snacks
        }
        if let match = slot(usual), !match.hidden { return usual }
        return visible.first?.slot
    }

    static func fetch(_ db: Database) throws -> MealSlots {
        try MealSlots(all: MealSlot.order(Column("sort_order"), Column("key")).fetchAll(db))
    }
}
