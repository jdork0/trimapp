import Foundation
import Observation

/// The food form's state and validation.
///
/// The user types values per the stated serving, as printed on the label.
/// With a serving amount, the food is stored per 100 g or mL and the serving
/// becomes its first portion. Without one, it is stored per serving. A food
/// that has a base unit and no portions loads per 100, with the serving
/// fields empty, and stays that way until the serving fields are filled.
///
/// Each field remembers what it loaded. A field the user didn't change keeps
/// its stored value exactly, as long as the serving amount didn't change.
///
/// A food loaded per 100 has known values for any serving, so filling in its
/// serving amount converts each field the user didn't change, and the stored
/// values stay exact (`convertUneditedFields`).
///
/// A food that isn't saved yet shows every nutrient, so its values can be
/// checked. On a saved food, a `NutrientField` that isn't in
/// `visibleNutrients` is never read from its text: it keeps its stored value,
/// converted only when the food changes between per serving and per 100
/// (`hiddenStored`).
@MainActor @Observable
final class FoodFormModel {
    /// In Canadian label order.
    enum Field: CaseIterable, Hashable {
        case kcal, fat, saturatedFat, transFat, carbs, fibre, sugars, protein
        case cholesterol, sodium, potassium, calcium, iron
        case vitaminA, vitaminD, vitaminC, folate, vitaminB12

        /// Nil for calories and the macros, which are always shown.
        var nutrientField: NutrientField? {
            switch self {
            case .kcal, .fat, .carbs, .protein: nil
            case .saturatedFat: .saturatedFat
            case .transFat: .transFat
            case .fibre: .fibre
            case .sugars: .sugars
            case .cholesterol: .cholesterol
            case .sodium: .sodium
            case .potassium: .potassium
            case .calcium: .calcium
            case .iron: .iron
            case .vitaminA: .vitaminA
            case .vitaminD: .vitaminD
            case .vitaminC: .vitaminC
            case .folate: .folate
            case .vitaminB12: .vitaminB12
            }
        }

        var title: String {
            switch self {
            case .kcal: "Calories"
            case .fat: "Fat"
            case .carbs: "Carbohydrate"
            case .protein: "Protein"
            default: nutrientField?.title ?? ""
            }
        }

        var unit: String { self == .kcal ? "kcal" : nutrientField?.unit ?? "g" }

        var keyPath: WritableKeyPath<Nutrients, Double?>? {
            switch self {
            case .kcal: nil
            case .fat: \.fat
            case .carbs: \.carbs
            case .protein: \.protein
            default: nutrientField?.keyPath
            }
        }
    }

    /// A portion after the first, as typed.
    struct ExtraPortion: Identifiable, Hashable {
        let id = UUID()
        var label: String
        var amount: String
        /// What was loaded, so an unchanged amount keeps its exact value.
        fileprivate var loaded: (text: String, value: Double)?

        init(label: String = "", amount: String = "") {
            self.label = label
            self.amount = amount
        }

        static func == (a: ExtraPortion, b: ExtraPortion) -> Bool {
            a.id == b.id && a.label == b.label && a.amount == b.amount
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
    }

    struct Invalid: Error {}

    // MARK: Carried through to the saved food

    let foodID: Int64?
    let source: FoodSource
    let barcode: String?
    let cnfID: Int?
    let notes: Set<DraftNote>
    /// A new food typed into the blank form is listed in the Foods tab; one
    /// from a search or scan result isn't. Unused when editing a saved food.
    let listsNewFood: Bool

    // MARK: Fields

    var name: String
    var brand: String
    var servingLabel: String
    var servingAmount: String {
        didSet {
            if servingAmount != oldValue { convertUneditedFields() }
        }
    }
    /// `.g` or `.ml`: the unit of the serving amount and of the extra portions.
    var servingUnit: Basis
    var values: [Field: String]
    var extraPortions: [ExtraPortion]
    /// The `NutrientField`s shown for a saved food, from the settings. The
    /// others keep their stored values. Empty, the safe default, until the
    /// view sets it. A new food shows them all.
    var visibleNutrients: Set<NutrientField> = []

    // MARK: What was loaded

    /// True when a food with a base unit and no portions was loaded.
    let loadedPer100: Bool
    private let loadedServingAmount: (text: String, value: Double?)
    private let loadedTexts: [Field: String]
    /// The texts the form last filled in. A field is unedited while it has an
    /// entry here and its text equals it. Used only with `loadedPer100`.
    private var filledTexts: [Field: String]
    /// The amount, in g or mL, that `filledTexts` are per.
    private var filledAmount = 100.0
    /// The stored values, per 100 or per serving. Nil for a blank form.
    private let loadedStored: Nutrients?
    /// The basis `loadedStored` is per. Nil for a blank form.
    private let loadedBasis: Basis?
    private let locale: Locale

    // MARK: Loading

    /// A blank form for a new manual food. A scan that found nothing passes
    /// its barcode, and any name and brand Open Food Facts had.
    init(name: String = "", brand: String? = nil, barcode: String? = nil, locale: Locale = .current) {
        foodID = nil
        source = .manual
        self.barcode = barcode
        cnfID = nil
        notes = []
        listsNewFood = true
        self.name = name
        self.brand = brand ?? ""
        servingLabel = ""
        servingAmount = ""
        servingUnit = .g
        values = [:]
        extraPortions = []
        loadedPer100 = false
        loadedServingAmount = ("", nil)
        loadedTexts = [:]
        filledTexts = [:]
        loadedStored = nil
        loadedBasis = nil
        self.locale = locale
    }

    /// A draft, or a saved food when `foodID` is given. A base-unit food is
    /// shown per its first portion, or per 100 when it has none.
    init(draft: FoodDraft, foodID: Int64? = nil, locale: Locale = .current) {
        self.foodID = foodID
        source = draft.source
        barcode = draft.barcode
        cnfID = draft.cnfID
        notes = draft.notes
        listsNewFood = false
        name = draft.name
        brand = draft.brand ?? ""
        self.locale = locale
        loadedStored = draft.per100OrServing
        loadedBasis = draft.basis

        let shown: Nutrients
        switch draft.basis {
        case .g, .ml:
            servingUnit = draft.basis
            if let first = draft.portions.first {
                let amountText = Format.decimal(first.amount, locale: locale)
                servingLabel = first.label
                servingAmount = amountText
                loadedServingAmount = (amountText, first.amount)
                shown = AmountMath.perServing(fromPer100: draft.per100OrServing, servingAmount: first.amount)
                extraPortions = draft.portions.dropFirst().map { portion in
                    var row = ExtraPortion(label: portion.label, amount: Format.decimal(portion.amount, locale: locale))
                    row.loaded = (row.amount, portion.amount)
                    return row
                }
                loadedPer100 = false
            } else {
                servingLabel = ""
                servingAmount = ""
                loadedServingAmount = ("", nil)
                shown = draft.per100OrServing
                extraPortions = []
                loadedPer100 = true
            }
        case .serving:
            servingUnit = .g
            servingLabel = draft.servingLabel ?? ""
            servingAmount = ""
            loadedServingAmount = ("", nil)
            shown = draft.per100OrServing
            extraPortions = []
            loadedPer100 = false
        }

        let texts = Self.texts(for: shown, locale: locale)
        values = texts
        loadedTexts = texts
        filledTexts = texts
    }

    /// Every field's text for `shown`.
    private static func texts(for shown: Nutrients, locale: Locale) -> [Field: String] {
        var texts: [Field: String] = [
            .kcal: Format.kcal(shown.kcal, locale: locale),
            .fat: shown.fat.map { Format.decimal($0, locale: locale) } ?? "",
            .carbs: shown.carbs.map { Format.decimal($0, locale: locale) } ?? "",
            .protein: shown.protein.map { Format.decimal($0, locale: locale) } ?? "",
        ]
        // Up to 3 decimals, so a small value such as 0.04 mg of iron isn't
        // shown, then saved, as 0.
        for field in Field.allCases {
            guard let nutrient = field.nutrientField else { continue }
            texts[field] = shown[keyPath: nutrient.keyPath].map { Format.editable($0, locale: locale) } ?? ""
        }
        return texts
    }

    // MARK: Derived state

    /// The basis the food will be saved with.
    var basis: Basis {
        if hasServingAmount || loadedPer100 {
            return servingUnit
        }
        return .serving
    }

    var hasServingAmount: Bool {
        !servingAmount.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// What the typed values are per, for the section header.
    var valuesHeader: String {
        let unit = servingUnit.baseUnitLabel ?? "g"
        if hasServingAmount {
            let label = servingLabel.trimmed.isEmpty ? "serving" : servingLabel.trimmed
            return "Per \(label) (\(servingAmount.trimmed) \(unit))"
        }
        if loadedPer100 {
            return "Per 100 \(unit)"
        }
        return "Per \(servingLabel.trimmed.isEmpty ? "serving" : servingLabel.trimmed)"
    }

    /// The calorie check on the values as typed. A value the form converted
    /// is checked unrounded: for a small serving, rounding alone could make
    /// the calories and macros disagree.
    var warning: CalorieWarning? {
        guard let kcal = checkedValue(.kcal) else { return nil }
        return CalorieCheck.warning(for: Nutrients(
            kcal: kcal, protein: checkedValue(.protein), fat: checkedValue(.fat), carbs: checkedValue(.carbs)))
    }

    /// Every reason the form can't be saved yet. Empty when it can.
    var problems: [String] {
        var result: [String] = []
        if name.trimmed.isEmpty {
            result.append("Enter a name.")
        }
        if (hasServingAmount || basis == .serving) && servingLabel.trimmed.isEmpty {
            result.append("Enter a serving label, such as “1 bar”.")
        }
        if hasServingAmount, (servingAmountValue ?? 0) <= 0 {
            result.append("The serving amount must be above 0.")
        }
        if (number(.kcal) ?? -1) < 0 {
            result.append("Enter calories of 0 or more.")
        }
        for field in Field.allCases where field != .kcal && isShown(field) {
            let text = (values[field] ?? "").trimmed
            if !text.isEmpty, (Format.parse(text, locale: locale) ?? -1) < 0 {
                result.append("\(field.title) must be empty or 0 or more.")
            }
        }
        if basis != .serving,
           extraPortions.contains(where: { $0.label.trimmed.isEmpty || (amountValue(of: $0) ?? 0) <= 0 }) {
            result.append("Each extra portion needs a label and an amount above 0.")
        }
        return result
    }

    // MARK: Saving

    /// The draft to save, or nil while `problems` isn't empty.
    func draft() -> FoodDraft? {
        guard problems.isEmpty else { return nil }
        let basis = basis
        let servingAmount = servingAmountValue
        // The amount the typed values are per; nil for a per-serving food.
        let valuesPer: Double? = basis == .serving ? nil : (servingAmount ?? 100)
        let baseUnchanged = loadedStored != nil && self.servingAmount == loadedServingAmount.text

        func stored(_ field: Field, _ loaded: Double?) -> Double? {
            if loadedPer100 ? isUnedited(field) : baseUnchanged && values[field] == loadedTexts[field] {
                return loaded
            }
            guard let typed = number(field) else { return nil }
            guard let valuesPer else { return typed }
            return typed * 100 / valuesPer
        }

        var nutrients = Nutrients(kcal: stored(.kcal, loadedStored?.kcal) ?? 0, protein: nil, fat: nil, carbs: nil)
        for field in Field.allCases {
            guard let keyPath = field.keyPath else { continue }
            nutrients[keyPath: keyPath] = isShown(field)
                ? stored(field, loadedStored?[keyPath: keyPath])
                : hiddenStored(keyPath, basis: basis, servingAmount: servingAmount)
        }

        var portions: [PortionValue] = []
        if basis != .serving {
            if let servingAmount {
                portions.append(PortionValue(label: servingLabel.trimmed, amount: servingAmount))
            }
            for row in extraPortions {
                portions.append(PortionValue(label: row.label.trimmed, amount: amountValue(of: row) ?? 0))
            }
        }

        return FoodDraft(
            name: name.trimmed,
            brand: brand.trimmed.isEmpty ? nil : brand.trimmed,
            source: source, barcode: barcode, cnfID: cnfID, basis: basis,
            servingLabel: basis == .serving ? servingLabel.trimmed : nil,
            per100OrServing: nutrients, portions: portions, notes: notes)
    }

    /// Whether saving would change the food, given this form's draft when it
    /// opened. Also true while the form can't be saved. Notes are left out:
    /// they are only shown, never saved, and a refresh can add one without
    /// changing any value.
    func hasChanges(since opened: FoodDraft?) -> Bool {
        guard var current = draft(), var opened else { return true }
        current.notes = []
        opened.notes = []
        return current != opened
    }

    /// "Refresh from Open Food Facts": a form showing `fresh`, keeping this
    /// form's food, name, brand and barcode. Nothing is saved.
    func refreshed(with fresh: FoodDraft) -> FoodFormModel {
        let current = FoodDraft(
            name: name.trimmed, brand: brand.trimmed.nonEmpty, source: source, barcode: barcode, cnfID: cnfID,
            basis: basis, servingLabel: nil, per100OrServing: Nutrients(kcal: 0, protein: nil, fat: nil, carbs: nil))
        let model = FoodFormModel(draft: current.refreshed(with: fresh), foodID: foodID, locale: locale)
        model.visibleNutrients = visibleNutrients
        return model
    }

    /// Saves the food: inserts it when the form is new, else updates it.
    @discardableResult
    func save(to database: AppDatabase) throws -> Food {
        guard let draft = draft() else { throw Invalid() }
        return try database.saveFood(draft, id: foodID, listed: listsNewFood)
    }

    // MARK: Helpers

    /// Every field for a new food. For a saved one, calories and macros
    /// always, and a `NutrientField` when it's visible.
    func isShown(_ field: Field) -> Bool {
        foodID == nil || (field.nutrientField.map(visibleNutrients.contains) ?? true)
    }

    private func isUnedited(_ field: Field) -> Bool {
        filledTexts[field].map { $0 == values[field] } ?? false
    }

    /// For a food loaded per 100: shows each unedited field per the serving
    /// amount, or per 100 again when the amount is cleared. An amount that
    /// isn't above 0 changes nothing. Always worked out from the stored
    /// values, so typing the amount digit by digit doesn't add up rounding.
    ///
    /// Hidden fields are included, so one that becomes visible while the form
    /// is open matches the header.
    private func convertUneditedFields() {
        guard loadedPer100, let loadedStored else { return }
        let texts: [Field: String]
        if !hasServingAmount {
            texts = loadedTexts
            filledAmount = 100
        } else if let amount = servingAmountValue, amount > 0 {
            texts = Self.texts(
                for: AmountMath.perServing(fromPer100: loadedStored, servingAmount: amount), locale: locale)
            filledAmount = amount
        } else {
            return
        }
        for field in Field.allCases {
            if isUnedited(field) {
                values[field] = texts[field]
                filledTexts[field] = texts[field]
            } else {
                // Edited from now on: without this, a later rounded text,
                // such as "0", could match what the user typed.
                filledTexts[field] = nil
            }
        }
    }

    /// A hidden field's stored value for the new `basis`: unchanged while
    /// the food stays per 100 or stays per serving. Otherwise converted with
    /// the serving amount: the new one when it becomes per 100, the loaded
    /// portion's when it becomes per serving. Nil when there's no amount.
    private func hiddenStored(
        _ keyPath: WritableKeyPath<Nutrients, Double?>, basis: Basis, servingAmount: Double?
    ) -> Double? {
        guard let value = loadedStored?[keyPath: keyPath], let loadedBasis else { return nil }
        switch (loadedBasis == .serving, basis == .serving) {
        case (true, true), (false, false):
            return value
        case (true, false):
            return servingAmount.map { value * 100 / $0 }
        case (false, true):
            return loadedServingAmount.value.map { value * $0 / 100 }
        }
    }

    /// The value behind a field's text: as typed, or unrounded when the form
    /// filled it in for a food loaded per 100.
    private func checkedValue(_ field: Field) -> Double? {
        guard loadedPer100, let loadedStored, isUnedited(field) else { return number(field) }
        let shown = AmountMath.perServing(fromPer100: loadedStored, servingAmount: filledAmount)
        guard let keyPath = field.keyPath else { return shown.kcal }
        return shown[keyPath: keyPath]
    }

    private func number(_ field: Field) -> Double? {
        Format.parse(values[field] ?? "", locale: locale)
    }

    private var servingAmountValue: Double? {
        guard hasServingAmount else { return nil }
        if servingAmount == loadedServingAmount.text, let value = loadedServingAmount.value {
            return value
        }
        return Format.parse(servingAmount, locale: locale)
    }

    private func amountValue(of row: ExtraPortion) -> Double? {
        if let loaded = row.loaded, loaded.text == row.amount {
            return loaded.value
        }
        return Format.parse(row.amount, locale: locale)
    }
}
