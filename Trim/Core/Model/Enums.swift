import Foundation

/// A meal slot's key, as stored in `log_entry.slot` and `meal_slot.key`.
/// Its name, order and whether it is hidden live in `meal_slot`
/// (`MealSlots`). The four built-in slots keep the keys they had when the
/// slots were fixed; slots the user adds get a generated key.
struct Slot: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    static let breakfast = Slot(rawValue: "breakfast")
    static let lunch = Slot(rawValue: "lunch")
    static let dinner = Slot(rawValue: "dinner")
    static let snacks = Slot(rawValue: "snacks")
}

/// What a food's nutrient values are relative to.
enum Basis: String, Codable, Sendable {
    /// Values per 100 g.
    case g
    /// Values per 100 mL.
    case ml
    /// Values per 1 serving.
    case serving

    var baseUnitLabel: String? {
        switch self {
        case .g: "g"
        case .ml: "mL"
        case .serving: nil
        }
    }
}

enum FoodSource: String, Codable, Sendable {
    case off, cnf, manual
}

enum EntryKind: String, Codable, Sendable {
    case food, quick
}

enum ExerciseMode: String, Codable, CaseIterable, Sendable {
    case addsToBudget = "adds_to_budget"
    case trackedOnly = "tracked_only"
    /// Exercise isn't shown or counted anywhere. Its entries stay in the
    /// database and in backups, and come back when tracking is turned on.
    case off = "off"
}

/// Which 7 days the Week screen shows: the 7 days ending on the day it is
/// on ("7 days ago"), or the calendar week that starts on one weekday.
enum WeekStart: String, CaseIterable, Sendable {
    case rolling
    case sunday, monday, tuesday, wednesday, thursday, friday, saturday

    /// The Gregorian weekday number, 1 = Sunday, or nil for `rolling`.
    var weekday: Int? {
        switch self {
        case .rolling: nil
        case .sunday: 1
        case .monday: 2
        case .tuesday: 3
        case .wednesday: 4
        case .thursday: 5
        case .friday: 6
        case .saturday: 7
        }
    }

    /// The 7 weekday cases, starting on `firstWeekday` (1 = Sunday), as
    /// `Calendar.firstWeekday` gives it.
    static func weekdays(firstWeekday: Int) -> [WeekStart] {
        let days = allCases.filter { $0 != .rolling }
        let shift = (firstWeekday - 1) % 7
        return Array(days[shift...] + days[..<shift])
    }
}

/// A named portion, in the food's base unit (g or mL).
struct PortionValue: Hashable, Codable, Sendable {
    var label: String
    var amount: Double
}

/// The unit an amount is entered in.
enum AmountUnit: Hashable, Sendable {
    /// Grams or millilitres, from the food's basis.
    case base
    case portion(label: String, amount: Double)
    case serving

    /// The text stored in `log_entry.unit`.
    var code: String {
        switch self {
        case .base: "base"
        case .portion: "portion"
        case .serving: "serving"
        }
    }
}
