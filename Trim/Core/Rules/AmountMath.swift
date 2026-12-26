import Foundation

/// Conversions between amounts, units and nutrient values.
enum AmountMath {
    /// The number an entry's stored nutrient values are multiplied by.
    ///
    /// | unit    | factor                          |
    /// | ------- | ------------------------------- |
    /// | base    | quantity / 100                  |
    /// | portion | quantity × portion amount / 100 |
    /// | serving | quantity (basis `serving` only) |
    ///
    /// Callers pass only units from `availableUnits` or `editUnits`; any
    /// other combination is a programming error.
    static func factor(unit: AmountUnit, quantity: Double, basis: Basis) -> Double {
        switch (unit, basis) {
        case (.base, .g), (.base, .ml):
            return quantity / 100
        case (.portion(_, let amount), .g), (.portion(_, let amount), .ml):
            return quantity * amount / 100
        case (.serving, .serving):
            return quantity
        default:
            preconditionFailure("Unit \(unit) is not available for basis \(basis)")
        }
    }

    /// Values per 100 g or mL, from values per serving of `servingAmount`.
    static func per100(fromPerServing values: Nutrients, servingAmount: Double) -> Nutrients {
        precondition(servingAmount > 0, "A serving amount must be above 0")
        return values.scaled(by: 100 / servingAmount)
    }

    /// Values per serving of `servingAmount`, from values per 100 g or mL.
    static func perServing(fromPer100 values: Nutrients, servingAmount: Double) -> Nutrients {
        values.scaled(by: servingAmount / 100)
    }

    /// The units an amount can be entered in: the base unit when there is
    /// one, then each portion in order, then `serving` for per-serving foods.
    static func availableUnits(basis: Basis, portions: [PortionValue]) -> [AmountUnit] {
        switch basis {
        case .g, .ml:
            [.base] + portions.map { .portion(label: $0.label, amount: $0.amount) }
        case .serving:
            [.serving]
        }
    }

    /// The unit a meal item uses now, from what it stored and the food as it
    /// is now; nil when the item is unavailable.
    ///
    /// * The item's basis must still be the food's basis, so 150 g never
    ///   becomes 150 mL.
    /// * `base` and `serving` then resolve to themselves.
    /// * A portion is matched by label to the first of the food's portions
    ///   with that label (`portions` in `sort_order`), and takes that
    ///   portion's current amount.
    static func resolve(
        unit: AmountUnit,
        itemBasis: Basis,
        foodBasis: Basis,
        portions: [PortionValue]
    ) -> AmountUnit? {
        guard itemBasis == foodBasis else { return nil }
        let resolved: AmountUnit? = switch unit {
        case .base, .serving:
            unit
        case .portion(let label, _):
            portions.first { $0.label == label }.map { .portion(label: $0.label, amount: $0.amount) }
        }
        guard let resolved, availableUnits(basis: foodBasis, portions: portions).contains(resolved) else {
            return nil
        }
        return resolved
    }

    /// The amount AmountSheet opens with: the last one used when its unit is
    /// still available, else 1 × the first portion, else 100 base units, else
    /// 1 serving.
    static func prefill(
        lastUse: (quantity: Double, unit: AmountUnit)?,
        basis: Basis,
        portions: [PortionValue]
    ) -> (quantity: Double, unit: AmountUnit) {
        let units = availableUnits(basis: basis, portions: portions)
        if let lastUse, units.contains(lastUse.unit) {
            return lastUse
        }
        if let first = portions.first, basis != .serving {
            return (1, .portion(label: first.label, amount: first.amount))
        }
        if basis == .serving {
            return (1, .serving)
        }
        return (100, .base)
    }
}
