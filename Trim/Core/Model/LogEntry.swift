import Foundation
import GRDB

/// One logged food or quick add (`log_entry` table). It holds a full copy of
/// the food's values, so later edits to the saved food don't change it.
struct LogEntry: Codable, Hashable, Identifiable, Sendable {
    var id: Int64?
    var date: LocalDate
    var slot: Slot
    /// Unix seconds. Orders entries within a slot, with `id` as tie-breaker.
    var createdAt: Double
    var kind: EntryKind
    var foodId: Int64?
    var name: String
    var brand: String?
    /// NULL only for quick adds.
    var source: FoodSource?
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
    var portionLabel: String?
    var portionAmount: Double?
    var quantity: Double
    /// The `unit` column: `base`, `portion` or `serving`.
    var unitCode: String

    enum CodingKeys: String, CodingKey {
        case id, date, slot, createdAt, kind, foodId, name, brand, source, barcode, cnfId
        case basis, servingLabel, kcal, protein, fat, carbs
        case saturatedFat, transFat, fibre, sugars, cholesterol, sodium, potassium, calcium, iron
        // The snake-case strategies map these to `vitamin_a` … `vitamin_b12`.
        case vitaminA, vitaminD, vitaminC, folate, vitaminB12
        case portionLabel, portionAmount, quantity
        case unitCode = "unit"
    }

    /// The stored values: per 100 base units, or per 1 serving.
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

    var amountUnit: AmountUnit {
        get {
            switch unitCode {
            case "portion":
                .portion(label: portionLabel ?? "", amount: portionAmount ?? 0)
            case "serving":
                .serving
            default:
                .base
            }
        }
        set {
            unitCode = newValue.code
            if case .portion(let label, let amount) = newValue {
                portionLabel = label
                portionAmount = amount
            } else {
                portionLabel = nil
                portionAmount = nil
            }
        }
    }

    /// The values for the amount eaten.
    var totals: Nutrients {
        nutrients.scaled(by: AmountMath.factor(unit: amountUnit, quantity: quantity, basis: basis))
    }
}

extension LogEntry: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "log_entry"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    static let food = belongsTo(Food.self)

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

/// One exercise (`exercise_entry` table), typed in or copied from a workout
/// in Apple Health.
struct ExerciseEntry: Codable, Hashable, Identifiable, Sendable {
    var id: Int64?
    var date: LocalDate
    var description: String
    /// 0 for a workout that came without calories.
    var kcal: Double
    /// Unix seconds. A synced workout's start, so a day lists them in order.
    var createdAt: Double

    // The rest is nil or false for typed-in exercise.

    /// The workout's ID in Apple Health.
    var healthUuid: String? = nil
    /// The bundle ID and name of the app that recorded the workout.
    var sourceId: String? = nil
    var sourceName: String? = nil
    /// Unix seconds.
    var startAt: Double? = nil
    var endAt: Double? = nil
    /// The user changed the calories, so a sync leaves them alone.
    var kcalEdited = false
    /// The user chose to count this workout over the ones it overlaps.
    var preferred = false

    /// Copied from Apple Health.
    var isSynced: Bool { healthUuid != nil }
}

extension ExerciseEntry: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "exercise_entry"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

/// A synced workout that was deleted in Trim (`health_deleted` table). A sync
/// leaves it out, and its day offers to restore it. Its calories aren't kept.
struct DeletedWorkout: Codable, Hashable, Identifiable, Sendable {
    var healthUuid: String
    var date: LocalDate
    var description: String
    var sourceName: String
    /// Unix seconds.
    var startAt: Double
    var endAt: Double

    var id: String { healthUuid }
}

extension DeletedWorkout: FetchableRecord, PersistableRecord {
    static let databaseTableName = "health_deleted"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase
}
