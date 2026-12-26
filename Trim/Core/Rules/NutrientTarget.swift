import Foundation

/// Health Canada's daily amount of a nutrient for an adult: the recommended
/// dietary allowance, or the adequate intake where there is none (fibre and
/// potassium). For sodium it is a limit: the chronic disease risk reduction
/// intake, above which eating less is expected to lower the risk.
///
/// From the dietary reference intake tables in `sources`, read 2026-12-25.
struct NutrientTarget: Hashable, Sendable {
    /// In the nutrient's own unit (`NutrientField.unit`).
    var amount: Double
    /// An amount to stay under, not to reach.
    var isLimit = false

    /// The pages the amounts were copied from, with their complete titles.
    static let sources = [
        ("Dietary reference intakes tables: Reference values for elements", "elements"),
        ("Dietary reference intakes tables: Reference values for vitamins", "vitamins"),
        ("Dietary reference intakes tables: Reference values for macronutrients", "macronutrients"),
    ].map { title, page in
        (title: title, url: URL(string: "https://www.canada.ca/en/health-canada/services/food-nutrition/healthy-eating/dietary-reference-intakes/tables/reference-values-\(page).html")!)
    }

    /// The youngest age with targets, as for suggested calories.
    static let youngestAge = CalorieSuggestion.youngestAge

    /// Nil under `youngestAge`, and for the nutrients with no amount by age
    /// and sex: saturated and trans fat, cholesterol and sugars.
    static func adult(_ field: NutrientField, sex: Sex, age: Int) -> NutrientTarget? {
        guard age >= youngestAge else { return nil }
        let male = sex == .male
        switch field {
        case .saturatedFat, .transFat, .cholesterol, .sugars:
            return nil
        case .fibre:
            return NutrientTarget(amount: age > 50 ? (male ? 30 : 21) : (male ? 38 : 25))
        case .sodium:
            return NutrientTarget(amount: 2300, isLimit: true)
        case .potassium:
            return NutrientTarget(amount: male ? 3400 : 2600)
        case .calcium:
            return NutrientTarget(amount: age > (male ? 70 : 50) ? 1200 : 1000)
        case .iron:
            return NutrientTarget(amount: male || age > 50 ? 8 : 18)
        case .vitaminA:
            return NutrientTarget(amount: male ? 900 : 700)
        case .vitaminD:
            return NutrientTarget(amount: age > 70 ? 20 : 15)
        case .vitaminC:
            return NutrientTarget(amount: male ? 90 : 75)
        case .folate:
            return NutrientTarget(amount: 400)
        case .vitaminB12:
            return NutrientTarget(amount: 2.4)
        }
    }
}

extension AppSettings {
    /// The targets for a day in `year`. Empty while they are off, or without
    /// an adult's age and sex. The age can be a year high, before the birthday.
    func nutrientTargets(inYear year: Int) -> [NutrientField: NutrientTarget] {
        guard nutrientsEnabled, nutrientTargetsEnabled, let sex, let birthYear else { return [:] }
        return NutrientField.allCases.reduce(into: [:]) { targets, field in
            targets[field] = NutrientTarget.adult(field, sex: sex, age: year - birthYear)
        }
    }
}
