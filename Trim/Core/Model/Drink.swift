import Foundation
import GRDB

/// A kind of alcoholic drink, as stored. The drink form lists `DrinkMenuItem`s.
enum DrinkType: String, CaseIterable, Codable, Sendable {
    case beer, wine, spirit, cider, seltzer, custom

    var title: String {
        switch self {
        case .beer: "Beer"
        case .wine: "Wine"
        case .spirit: "Spirit"
        case .cider: "Cider"
        case .seltzer: "Seltzer"
        case .custom: "Custom"
        }
    }

    /// The volume a new drink of this type starts with: the Canadian
    /// standard-drink serving (341 mL bottle, 142 mL glass, 43 mL shot), or
    /// the usual 355 mL can for seltzer. Nil for custom: the user types it.
    var defaultVolume: Double? {
        switch self {
        case .beer, .cider: 341
        case .wine: 142
        case .spirit: 43
        case .seltzer: 355
        case .custom: nil
        }
    }

    /// The sub-types offered for this type, in menu order. The first is
    /// the default.
    var subtypes: [DrinkSubtype] {
        DrinkSubtype.all.filter { $0.type == self }
    }
}

/// One entry of the drink form's Type menu: a type with its sub-types, except
/// that cider and cooler, both stored as `.cider`, each get their own entry.
struct DrinkMenuItem: Hashable, Sendable, Identifiable {
    var type: DrinkType
    var title: String
    /// The kinds offered under this entry. The first is the default.
    var subtypes: [DrinkSubtype]

    var id: String { subtypes[0].id }

    /// The menu, in order.
    static let all: [DrinkMenuItem] = DrinkType.allCases.flatMap { type in
        type == .cider
            ? type.subtypes.map { DrinkMenuItem(type: type, title: $0.title, subtypes: [$0]) }
            : [DrinkMenuItem(type: type, title: type.title, subtypes: type.subtypes)]
    }

    /// The entry holding a stored drink. A code this build doesn't know goes
    /// to its type's first entry.
    static func containing(type: DrinkType, code: String) -> DrinkMenuItem {
        let items = all.filter { $0.type == type }
        return items.first { $0.subtypes.contains { $0.code == code } } ?? items[0]
    }
}

/// One entry of the sub-type catalog. Carbs are per 100 mL, taken from the
/// Canadian Nutrient File's per-100 g values. Most drinks are 0.95–1.05 g/mL,
/// so that is within 5%. Liqueur, at about 1.1 g/mL, comes out about 10% low;
/// accepted, since its value is already the middle of a 32–47 g range.
struct DrinkSubtype: Hashable, Sendable, Identifiable {
    var type: DrinkType
    /// The code stored in `drink_entry.subtype`, unique within its type.
    var code: String
    var title: String
    var carbsPer100mL: Double
    /// The ABV, in percent, a new drink of this sub-type starts with. Nil
    /// for custom: the user types it.
    var defaultABV: Double?

    var id: String { "\(type.rawValue)/\(code)" }

    /// Looks up a stored code. Nil when the code is unknown, or belongs to
    /// another type.
    static func find(type: DrinkType, code: String) -> DrinkSubtype? {
        all.first { $0.type == type && $0.code == code }
    }

    /// The catalog. Sources are CNF food ids, except for three estimates:
    /// - Sparkling wine, which CNF doesn't have. Its 1.5 g is for brut: at
    ///   most 12 g/L of sugar under the EU wine labelling rules (1.2 g per
    ///   100 mL), plus about 0.3 g of other carbohydrate.
    /// - Strong beer. CNF 7618 (9.6% alcohol) has 0.27 g, less than light
    ///   beer, which doesn't fit real strong beers: listed values run from
    ///   about 3 g (malt liquor) through 5.5–7 g (strong IPA, Belgian ale)
    ///   to 8.5 g (barley wine). 5.5 g is about the middle.
    /// - Seltzer. 0.6 g is about 2 g in a 355 mL can, a typical label. With
    ///   the alcohol that is about 21 kcal per 1% in a can: 107 kcal at 5%
    ///   (labels: about 100) and 165 at 8% (160–180). 20 brands listed by
    ///   VinePair average 21.6 kcal per 1%.
    ///
    /// Custom's entry only gives it a code. Its calories are typed, and its
    /// carbs come from `DrinkMath.customEstimate`, not from here.
    static let all: [DrinkSubtype] = [
        DrinkSubtype(type: .beer, code: "regular", title: "Regular", carbsPer100mL: 3.6, defaultABV: 5),       // CNF 2943
        DrinkSubtype(type: .beer, code: "light", title: "Light", carbsPer100mL: 1.6, defaultABV: 4),           // CNF 2835
        DrinkSubtype(type: .beer, code: "strong", title: "Strong", carbsPer100mL: 5.5, defaultABV: 8),         // estimate, see above
        DrinkSubtype(type: .beer, code: "non_alcoholic", title: "Non-alcoholic", carbsPer100mL: 8.0, defaultABV: 0.5), // CNF 2966
        DrinkSubtype(type: .wine, code: "red", title: "Red", carbsPer100mL: 2.6, defaultABV: 12),              // CNF 2850
        DrinkSubtype(type: .wine, code: "white", title: "White", carbsPer100mL: 2.6, defaultABV: 12),          // CNF 2852
        DrinkSubtype(type: .wine, code: "rose", title: "Rosé", carbsPer100mL: 3.8, defaultABV: 12),            // CNF 7619
        DrinkSubtype(type: .wine, code: "sparkling", title: "Sparkling", carbsPer100mL: 1.5, defaultABV: 12),  // estimate, not in CNF
        DrinkSubtype(type: .wine, code: "dessert", title: "Dessert / fortified", carbsPer100mL: 13.7, defaultABV: 18), // CNF 2848
        DrinkSubtype(type: .spirit, code: "straight", title: "Straight", carbsPer100mL: 0, defaultABV: 40),    // CNF 2844, 2952
        DrinkSubtype(type: .spirit, code: "liqueur", title: "Liqueur", carbsPer100mL: 35, defaultABV: 25),     // CNF 2924, 2936, 2843
        DrinkSubtype(type: .cider, code: "hard_cider", title: "Cider", carbsPer100mL: 5.9, defaultABV: 5), // CNF 7617
        DrinkSubtype(type: .cider, code: "cooler", title: "Cooler", carbsPer100mL: 10.1, defaultABV: 5),       // CNF 7615
        DrinkSubtype(type: .seltzer, code: "hard_seltzer", title: "Hard seltzer", carbsPer100mL: 0.6, defaultABV: 5), // estimate, see above
        DrinkSubtype(type: .custom, code: "custom", title: "Custom", carbsPer100mL: 0, defaultABV: nil),       // values typed by the user
    ]
}

/// One logged drink (`drink_entry` table). `kcal` and `carbs` are the
/// entry's totals, count included, worked out when it was saved, so a later
/// change to the catalog doesn't change past entries.
struct DrinkEntry: Codable, Hashable, Identifiable, Sendable {
    var id: Int64?
    var date: LocalDate
    /// Unix seconds.
    var createdAt: Double
    var type: DrinkType
    /// A `DrinkSubtype.code`. Kept as text: a backup from a newer build may
    /// hold a code this build doesn't know.
    var subtype: String
    /// Percent alcohol by volume.
    var abv: Double
    /// The volume of one drink, in mL.
    var volumeMl: Double
    var count: Int
    var kcal: Double
    var carbs: Double
    /// The meal slot the drink is listed in. Nil: no slot, listed in the
    /// Alcohol section.
    var slot: Slot? = nil

    /// The catalog entry, or nil for a code this build doesn't know.
    var catalogSubtype: DrinkSubtype? {
        DrinkSubtype.find(type: type, code: subtype)
    }

    /// "Beer · Regular", or only "Seltzer" for the one sub-type of its menu
    /// entry. An unknown sub-type shows its raw code.
    var title: String {
        guard let catalogSubtype else { return "\(type.title) · \(subtype)" }
        let item = DrinkMenuItem.containing(type: type, code: subtype)
        return item.subtypes.count == 1 ? item.title : "\(item.title) · \(catalogSubtype.title)"
    }

    var standardDrinks: Double {
        DrinkMath.standardDrinks(abv: abv, volume: volumeMl, count: count)
    }
}

extension DrinkEntry: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "drink_entry"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
