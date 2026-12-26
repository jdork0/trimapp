import Foundation

/// A note shown on the food form about where the values came from.
enum DraftNote: Hashable, Sendable {
    case convertedFromKJ
    case perServingDerived
}

/// Every food source produces a `FoodDraft` before the form or the save step.
struct FoodDraft: Hashable, Sendable {
    var name: String
    var brand: String?
    var source: FoodSource
    var barcode: String?
    var cnfID: Int?
    var basis: Basis
    var servingLabel: String?
    /// Per 100 base units for `g`/`ml`, or per 1 serving for `serving`.
    var per100OrServing: Nutrients
    var portions: [PortionValue] = []
    var notes: Set<DraftNote> = []

    /// Used by "Refresh from Open Food Facts": keeps this draft's name, brand
    /// and barcode, and takes everything else from `fresh`.
    func refreshed(with fresh: FoodDraft) -> FoodDraft {
        var result = fresh
        result.name = name
        result.brand = brand
        result.barcode = barcode
        result.source = .off
        return result
    }
}

extension FoodDraft {
    /// A saved food as a draft, for editing it in the form.
    init(food: Food, portions: [Portion]) {
        self.init(
            name: food.name, brand: food.brand, source: food.source, barcode: food.barcode,
            cnfID: food.cnfId, basis: food.basis, servingLabel: food.servingLabel,
            per100OrServing: food.nutrients,
            portions: portions.sorted { $0.sortOrder < $1.sortOrder }.map(\.value))
    }
}
