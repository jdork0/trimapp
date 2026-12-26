import Foundation

/// A menu item from the bundled restaurant database, with every value the
/// restaurant reports for one serving. Nil means not reported. Calcium and
/// iron come in mg or as a percent of the daily value, as the restaurant
/// gives them.
struct RestaurantItem: Hashable, Identifiable, Sendable {
    let id: Int
    /// The restaurant's display name, e.g. "Harvey's"; saved as the brand.
    let restaurant: String
    let category: String
    let name: String
    let servingGrams: Double?
    let kcal: Double
    let fat: Double?
    let saturatedFat: Double?
    let transFat: Double?
    let cholesterolMg: Double?
    let sodiumMg: Double?
    let carbs: Double?
    let fiber: Double?
    let sugars: Double?
    let protein: Double?
    let calciumMg: Double?
    let potassiumMg: Double?
    let ironMg: Double?
    let calciumDV: Double?
    let ironDV: Double?
    /// The restaurant's allergen statement, e.g. "Milk, Soy, Wheat".
    let allergens: String?
    /// What the values include, or how to count a larger size.
    let note: String?

    /// Health Canada's Daily Values (Table of Daily Values, 2022, "Any other
    /// case"), for turning a percent into mg.
    static let calciumDailyValueMg = 1300.0
    static let ironDailyValueMg = 18.0

    /// The values the app tracks, for one serving. Calcium and iron given
    /// only as a percent of the Daily Value are converted to mg. A negative
    /// value is treated as unknown. No menu gives vitamins, so they stay
    /// unknown.
    var perServing: Nutrients {
        func checked(_ value: Double?) -> Double? {
            value.flatMap { $0 >= 0 ? $0 : nil }
        }
        return Nutrients(
            kcal: kcal, protein: protein, fat: fat, carbs: carbs,
            saturatedFat: checked(saturatedFat), transFat: checked(transFat),
            cholesterol: checked(cholesterolMg), sodium: checked(sodiumMg), fibre: checked(fiber),
            sugars: checked(sugars), potassium: checked(potassiumMg),
            calcium: checked(calciumMg ?? calciumDV.map { $0 / 100 * Self.calciumDailyValueMg }),
            iron: checked(ironMg ?? ironDV.map { $0 / 100 * Self.ironDailyValueMg }))
    }

    /// "1 serving (157 g)", or "1 serving" with no weight.
    var servingLabel: String {
        guard let servingGrams else { return "1 serving" }
        return "1 serving (\(servingGrams.formatted(.number.precision(.fractionLength(0...1)))) g)"
    }
}

/// One restaurant search result.
struct RestaurantHit: Hashable, Identifiable, Sendable {
    let item: RestaurantItem
    /// The saved food with the item's name and restaurant, if there is one.
    let saved: Food?

    var id: Int { item.id }
}

/// A restaurant whose menu is bundled. The tests use it to check the
/// bundled file; no screen shows it.
struct RestaurantSource: Hashable, Sendable {
    let name: String
    /// Where the values come from: a URL or a document's title.
    let source: String
    /// When the source was published or saved.
    let edition: String
}

enum RestaurantMapper {
    /// A draft for saving a menu item: per serving, with the restaurant as
    /// the brand. The source is `manual`, because the schema has no
    /// restaurant source; the brand says where it came from.
    static func draft(_ item: RestaurantItem) -> FoodDraft {
        FoodDraft(
            name: item.name, brand: item.restaurant, source: .manual, barcode: nil, cnfID: nil, basis: .serving,
            servingLabel: item.servingLabel, per100OrServing: item.perServing)
    }
}
