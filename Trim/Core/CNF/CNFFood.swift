import Foundation

/// A food from the bundled Canadian Nutrient File. Values are per 100 g.
/// This file imports only Foundation, so `Core/Rules` can use the type.
struct CNFFood: Hashable, Identifiable, Sendable {
    let id: Int
    let name: String
    let per100g: Nutrients
    /// True when the food was found through an alias equal to the whole query.
    var viaAlias: Bool = false
}

/// A CNF household measure, already converted to grams.
struct CNFMeasure: Hashable, Sendable {
    let label: String
    let grams: Double
}

enum CNFMapper {
    /// A draft for saving a CNF food: basis `g`, with the measures as
    /// portions in CNF order.
    static func draft(food: CNFFood, measures: [CNFMeasure], shortName: String) -> FoodDraft {
        FoodDraft(
            name: shortName, brand: nil, source: .cnf, barcode: nil, cnfID: food.id, basis: .g,
            servingLabel: nil, per100OrServing: food.per100g,
            portions: measures.map { PortionValue(label: $0.label, amount: $0.grams) })
    }
}
