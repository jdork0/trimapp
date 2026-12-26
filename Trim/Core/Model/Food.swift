import Foundation
import GRDB

/// A saved food, used as a template for log entries (`food` table).
struct Food: Codable, Hashable, Identifiable, Sendable {
    var id: Int64?
    var name: String
    var brand: String?
    var source: FoodSource
    /// The normalized 13-digit key.
    var barcode: String?
    var cnfId: Int?
    var basis: Basis
    var servingLabel: String?
    var kcal: Double
    var protein: Double?
    var fat: Double?
    var carbs: Double?
    /// The `NutrientField`s, in their units; nil when unknown.
    var saturatedFat: Double? = nil
    var transFat: Double? = nil
    var fibre: Double? = nil
    var sugars: Double? = nil
    var cholesterol: Double? = nil
    var sodium: Double? = nil
    var potassium: Double? = nil
    var calcium: Double? = nil
    var iron: Double? = nil
    var vitaminA: Double? = nil
    var vitaminD: Double? = nil
    var vitaminC: Double? = nil
    var folate: Double? = nil
    var vitaminB12: Double? = nil
    /// Unix seconds.
    var createdAt: Double
    var updatedAt: Double
    /// Listed in the Foods tab; false keeps it under "Logged foods".
    var listed: Bool = false

    /// Per 100 base units, or per 1 serving.
    var nutrients: Nutrients {
        get {
            Nutrients(
                kcal: kcal, protein: protein, fat: fat, carbs: carbs,
                saturatedFat: saturatedFat, transFat: transFat, cholesterol: cholesterol, sodium: sodium,
                fibre: fibre, sugars: sugars, potassium: potassium, calcium: calcium, iron: iron,
                vitaminA: vitaminA, vitaminD: vitaminD, vitaminC: vitaminC, folate: folate, vitaminB12: vitaminB12)
        }
        set {
            kcal = newValue.kcal
            protein = newValue.protein
            fat = newValue.fat
            carbs = newValue.carbs
            saturatedFat = newValue.saturatedFat
            transFat = newValue.transFat
            fibre = newValue.fibre
            sugars = newValue.sugars
            cholesterol = newValue.cholesterol
            sodium = newValue.sodium
            potassium = newValue.potassium
            calcium = newValue.calcium
            iron = newValue.iron
            vitaminA = newValue.vitaminA
            vitaminD = newValue.vitaminD
            vitaminC = newValue.vitaminC
            folate = newValue.folate
            vitaminB12 = newValue.vitaminB12
        }
    }

    /// "g", "mL", or nil for per-serving foods.
    var baseUnitLabel: String? { basis.baseUnitLabel }
}

extension Food: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "food"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    static let portions = hasMany(Portion.self)
    static let entries = hasMany(LogEntry.self)

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

/// A named portion of a `g` or `ml` food (`portion` table).
struct Portion: Codable, Hashable, Identifiable, Sendable {
    var id: Int64?
    var foodId: Int64
    var label: String
    /// In the food's base unit.
    var amount: Double
    var sortOrder: Int

    var value: PortionValue { PortionValue(label: label, amount: amount) }
}

extension Portion: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "portion"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    static let food = belongsTo(Food.self)

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
