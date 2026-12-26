import Foundation

/// Turns an Open Food Facts product into a `FoodDraft`, using label values
/// from `nutriments` only.
enum OFFMapper {
    static let kJPerKcal = 4.184

    /// Nil only when no energy value can be found at all.
    static func draft(from product: OFFProduct, barcode: String) -> FoodDraft? {
        let servingQuantity = product.servingQuantity.flatMap { $0 > 0 ? $0 : nil }
        let servingLabel = product.servingSize?.trimmed.nonEmpty
        let base = baseUnit(product)
        var notes: Set<DraftNote> = []

        // The choice of per-100 or per-serving values is made once per
        // product, never per field.
        let basis: Basis
        let values: Nutrients
        var portions: [PortionValue] = []

        if let kcal = energy(product, suffix: "_100g", notes: &notes) {
            basis = base
            values = withoutImpossible(nutrients(product, kcal: kcal, suffix: "_100g"))
        } else if let kcal = energy(product, suffix: "_serving", notes: &notes) {
            let perServing = nutrients(product, kcal: kcal, suffix: "_serving")
            if let servingQuantity {
                basis = base
                values = withoutImpossible(
                    AmountMath.per100(fromPerServing: perServing, servingAmount: servingQuantity))
                notes.insert(.perServingDerived)
            } else {
                basis = .serving
                values = perServing
            }
        } else {
            return nil
        }

        if basis != .serving, let servingQuantity {
            portions.append(PortionValue(label: servingLabel ?? "1 serving", amount: servingQuantity))
        }

        return FoodDraft(
            name: product.productName?.trimmed ?? "",
            brand: firstBrand(product.brands),
            source: .off,
            barcode: barcode,
            cnfID: nil,
            basis: basis,
            servingLabel: basis == .serving ? (servingLabel ?? "1 serving") : nil,
            per100OrServing: values,
            portions: portions,
            notes: notes)
    }

    /// Each `NutrientField`'s `nutriments` keys, the first found wins. Open
    /// Food Facts gives every value in g, so mg fields are × 1000 and µg
    /// fields × 1,000,000.
    static let fieldKeys: [(field: NutrientField, keys: [String], factor: Double)] = [
        (.saturatedFat, ["saturated-fat"], 1), (.transFat, ["trans-fat"], 1), (.fibre, ["fiber"], 1),
        (.sugars, ["sugars"], 1), (.cholesterol, ["cholesterol"], 1000), (.sodium, ["sodium"], 1000),
        (.potassium, ["potassium"], 1000), (.calcium, ["calcium"], 1000), (.iron, ["iron"], 1000),
        (.vitaminA, ["vitamin-a"], 1_000_000), (.vitaminD, ["vitamin-d"], 1_000_000),
        (.vitaminC, ["vitamin-c"], 1000), (.folate, ["vitamin-b9", "folates"], 1_000_000),
        (.vitaminB12, ["vitamin-b12"], 1_000_000),
    ]

    /// The values for `suffix` (`_100g` or `_serving`). A negative value of
    /// a `NutrientField` is treated as unknown: the database refuses it.
    private static func nutrients(_ product: OFFProduct, kcal: Double, suffix: String) -> Nutrients {
        var values = Nutrients(
            kcal: kcal,
            protein: product.nutriment("proteins" + suffix),
            fat: product.nutriment("fat" + suffix),
            carbs: product.nutriment("carbohydrates" + suffix))
        for (field, keys, factor) in fieldKeys {
            let value = keys.lazy.compactMap { product.nutriment($0 + suffix) }.first
            values[keyPath: field.keyPath] = value.flatMap { $0 >= 0 ? $0 * factor : nil }
        }
        return values
    }

    /// Per-100 values with each `NutrientField` above 100 g per 100 g made
    /// unknown. Some products carry mistyped values, such as sodium 37000 g
    /// per 100 mL. Calories and macros are kept as they are. Per-serving
    /// values with no serving weight can't be checked.
    private static func withoutImpossible(_ per100: Nutrients) -> Nutrients {
        var values = per100
        for (field, _, factor) in fieldKeys where (values[keyPath: field.keyPath] ?? 0) / factor > 100 {
            values[keyPath: field.keyPath] = nil
        }
        return values
    }

    /// The first entry of the comma-separated `brands` list, trimmed.
    static func firstBrand(_ brands: String?) -> String? {
        brands?.split(separator: ",").first.map { String($0).trimmed }?.nonEmpty
    }

    /// kcal for `suffix` (`_100g` or `_serving`): `energy-kcal`, else
    /// `energy-kj` or `energy` (both kJ) ÷ 4.184 with `.convertedFromKJ`.
    private static func energy(_ product: OFFProduct, suffix: String, notes: inout Set<DraftNote>) -> Double? {
        if let kcal = product.nutriment("energy-kcal" + suffix) {
            return kcal
        }
        if let kJ = product.nutriment("energy-kj" + suffix) ?? product.nutriment("energy" + suffix) {
            notes.insert(.convertedFromKJ)
            return kJ / kJPerKcal
        }
        return nil
    }

    /// `ml` when a quantity unit is "ml" or the `quantity` text ends in ml,
    /// cl or l; otherwise `g`.
    private static func baseUnit(_ product: OFFProduct) -> Basis {
        let units = [product.servingQuantityUnit, product.productQuantityUnit]
            .compactMap { $0?.trimmed.lowercased() }
        if units.contains("ml") {
            return .ml
        }
        if let quantity = product.quantity?.trimmed,
           quantity.range(of: #"\d\s*(ml|cl|l)$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return .ml
        }
        return .g
    }
}
