import Foundation

/// Calories, macros, the other nutrients on a Canadian Nutrition Facts
/// table and 5 vitamins. A `nil` value means unknown, which is different from 0. Sums add
/// an unknown value as 0.
struct Nutrients: Hashable, Codable, Sendable {
    var kcal: Double
    var protein: Double?
    var fat: Double?
    var carbs: Double?
    /// g
    var saturatedFat: Double? = nil
    /// g
    var transFat: Double? = nil
    /// mg
    var cholesterol: Double? = nil
    /// mg
    var sodium: Double? = nil
    /// g
    var fibre: Double? = nil
    /// g
    var sugars: Double? = nil
    /// mg
    var potassium: Double? = nil
    /// mg
    var calcium: Double? = nil
    /// mg
    var iron: Double? = nil
    /// µg RAE
    var vitaminA: Double? = nil
    /// µg
    var vitaminD: Double? = nil
    /// mg
    var vitaminC: Double? = nil
    /// µg DFE
    var folate: Double? = nil
    /// µg
    var vitaminB12: Double? = nil

    /// Every optional value: the macros, then the `NutrientField`s.
    /// Computed: key paths aren't `Sendable`, so they can't be a stored static.
    static var optionalKeyPaths: [WritableKeyPath<Nutrients, Double?>] {
        [\.protein, \.fat, \.carbs] + NutrientField.allCases.map(\.keyPath)
    }

    /// Multiplies every known value by `factor`. Unknown stays unknown.
    func scaled(by factor: Double) -> Nutrients {
        var result = self
        result.kcal = kcal * factor
        for keyPath in Self.optionalKeyPaths {
            result[keyPath: keyPath] = self[keyPath: keyPath].map { $0 * factor }
        }
        return result
    }
}

/// The nutrients besides calories, fat, carbohydrate and protein: the other
/// 9 on a Canadian Nutrition Facts table, in the table's order, then 5
/// vitamins in the order of Health Canada's additional nutrients. Each can
/// be hidden. The raw values are the column names and are stored in the
/// `nutrients_hidden` setting.
enum NutrientField: String, CaseIterable, Hashable, Sendable {
    case saturatedFat = "saturated_fat"
    case transFat = "trans_fat"
    case fibre
    case sugars
    case cholesterol
    case sodium
    case potassium
    case calcium
    case iron
    case vitaminA = "vitamin_a"
    case vitaminD = "vitamin_d"
    case vitaminC = "vitamin_c"
    case folate
    case vitaminB12 = "vitamin_b12"

    var title: String {
        switch self {
        case .saturatedFat: "Saturated"
        case .transFat: "Trans"
        case .fibre: "Fibre"
        case .sugars: "Sugars"
        case .cholesterol: "Cholesterol"
        case .sodium: "Sodium"
        case .potassium: "Potassium"
        case .calcium: "Calcium"
        case .iron: "Iron"
        case .vitaminA: "Vitamin A"
        case .vitaminD: "Vitamin D"
        case .vitaminC: "Vitamin C"
        case .folate: "Folate"
        case .vitaminB12: "Vitamin B12"
        }
    }

    /// "g", "mg" or "µg". Vitamin A is in µg RAE and folate in µg DFE.
    var unit: String {
        switch self {
        case .saturatedFat, .transFat, .fibre, .sugars: "g"
        case .cholesterol, .sodium, .potassium, .calcium, .iron, .vitaminC: "mg"
        case .vitaminA, .vitaminD, .folate, .vitaminB12: "µg"
        }
    }

    /// Shown under Fat or Carbohydrate on the label.
    var isIndented: Bool {
        switch self {
        case .saturatedFat, .transFat, .fibre, .sugars: true
        default: false
        }
    }

    var keyPath: WritableKeyPath<Nutrients, Double?> {
        switch self {
        case .saturatedFat: \.saturatedFat
        case .transFat: \.transFat
        case .fibre: \.fibre
        case .sugars: \.sugars
        case .cholesterol: \.cholesterol
        case .sodium: \.sodium
        case .potassium: \.potassium
        case .calcium: \.calcium
        case .iron: \.iron
        case .vitaminA: \.vitaminA
        case .vitaminD: \.vitaminD
        case .vitaminC: \.vitaminC
        case .folate: \.folate
        case .vitaminB12: \.vitaminB12
        }
    }
}
