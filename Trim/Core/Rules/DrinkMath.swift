import Foundation

/// Estimates for a drink: calories, carbs and Canadian standard drinks.
enum DrinkMath {
    /// Grams per mL of ethanol.
    static let ethanolDensity = 0.789
    /// kcal per gram of ethanol.
    static let kcalPerGramEthanol = 7.0
    /// kcal per gram of carbohydrate.
    static let kcalPerGramCarbs = 4.0
    /// A Canadian standard drink: 17.05 mL (13.45 g) of pure alcohol, from
    /// Health Canada and Canada's Guidance on Alcohol and Health (CCSA, 2023).
    /// It equals 341 mL of 5% beer, 142 mL of 12% wine or 43 mL of 40% spirits.
    static let standardDrinkMl = 17.05

    /// mL of pure alcohol in `count` drinks of `volume` mL at `abv` percent.
    static func ethanolMl(abv: Double, volume: Double, count: Int) -> Double {
        volume * Double(count) * abv / 100
    }

    static func ethanolGrams(abv: Double, volume: Double, count: Int) -> Double {
        ethanolMl(abv: abv, volume: volume, count: count) * ethanolDensity
    }

    /// The total kcal and carbs for `count` drinks. Protein and fat count
    /// as 0. Glycerol is left out, so wine comes out about 10–15% low.
    static func estimate(subtype: DrinkSubtype, abv: Double, volume: Double, count: Int) -> (kcal: Double, carbs: Double) {
        let carbs = volume * Double(count) / 100 * subtype.carbsPer100mL
        let kcal = ethanolGrams(abv: abv, volume: volume, count: count) * kcalPerGramEthanol + carbs * kcalPerGramCarbs
        return (kcal, carbs)
    }

    /// The total kcal and carbs for `count` custom drinks of `kcalPerDrink`
    /// each. The carbs are `estimate` solved the other way: the calories the
    /// alcohol doesn't explain, at 4 kcal per gram, and 0 when it explains
    /// them all. Too high for a drink with fat, such as a cream liqueur.
    static func customEstimate(
        kcalPerDrink: Double, abv: Double, volume: Double, count: Int
    ) -> (kcal: Double, carbs: Double) {
        let kcal = kcalPerDrink * Double(count)
        let ethanolKcal = ethanolGrams(abv: abv, volume: volume, count: count) * kcalPerGramEthanol
        return (kcal, max(0, kcal - ethanolKcal) / kcalPerGramCarbs)
    }

    static func standardDrinks(abv: Double, volume: Double, count: Int) -> Double {
        ethanolMl(abv: abv, volume: volume, count: count) / standardDrinkMl
    }
}
