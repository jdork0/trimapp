import Foundation

/// A food, meal or recipe in a file that one person sends to another.
///
/// The file is JSON: `{"version": 1}` with a `food`, a `meal` or a `recipe`.
/// Files already sent stay on other people's phones, so version 1's keys,
/// `Nutrients`' among them, can't be renamed: `SharedItemTests` opens a saved
/// one. A change that older builds would misread needs a new version number.
///
/// The app and its file preview (`TrimPreview`) both use this, so it can't
/// use the database.
enum SharedItem: Hashable, Sendable {
    case food(SharedFood)
    /// A meal, or a recipe when it has servings.
    case group(SharedGroup)

    static let version = 1
    static let fileExtension = "trimfood"
    /// The largest file that is read.
    static let maxBytes = 1_000_000

    /// Every item in the file, the ones inside a meal's recipes included.
    fileprivate static let maxItems = 200
    fileprivate static let maxTextLength = 200
    /// For every number, stored or worked out.
    fileprivate static let maxValue = 1_000_000.0

    var name: String {
        switch self {
        case .food(let food): food.name
        case .group(let group): group.name
        }
    }
}

struct SharedFood: Hashable, Codable, Sendable {
    var name: String
    var brand: String?
    var source: FoodSource
    var barcode: String?
    var cnfID: Int?
    var basis: Basis
    /// Only for basis `serving`.
    var servingLabel: String?
    /// Per 100 g or mL, or per 1 serving.
    var nutrients: Nutrients
    /// Only for basis `g` and `ml`.
    var portions: [PortionValue]
}

struct SharedGroup: Hashable, Codable, Sendable {
    var name: String
    /// Only for a recipe.
    var servings: Double?
    var items: [SharedEntry]

    var isRecipe: Bool { servings != nil }
}

/// A food in a meal or recipe, or a recipe in a meal, with its amount.
struct SharedEntry: Hashable, Sendable {
    var item: SharedItem
    var quantity: Double
    /// `AmountUnit.code`.
    var unit: String
    /// The label of one of the food's portions, for unit `portion`.
    var portion: String?
}

// MARK: Errors

enum SharedItemError: Error, LocalizedError, Equatable {
    case damaged
    case newerVersion
    case tooManyItems
    /// A name is empty or too long, or a number is out of range.
    case notAllowed(name: String)
    case empty(name: String)
    /// An item's amount no longer fits its food.
    case unavailable(name: String, group: String)

    var errorDescription: String? {
        switch self {
        case .damaged: "This file is damaged, or it isn't from Trim."
        case .newerVersion: "This was shared from a newer version of Trim. Update Trim to open it."
        case .tooManyItems: "This has too many items to share. The limit is \(SharedItem.maxItems)."
        case .notAllowed(let name): "\(name) can't be shared, because a name or number in it is missing, too long or too large."
        case .empty(let name): "\(name) has no items."
        case .unavailable(let name, let group):
            "\(name)'s amount in \(group) no longer fits the saved food. Edit it in \(group) first."
        }
    }
}

// MARK: Reading and writing

extension SharedItem {
    private struct File: Codable {
        var version: Int
        var item: SharedItem

        enum CodingKeys: String, CodingKey { case version }

        init(item: SharedItem) {
            version = SharedItem.version
            self.item = item
        }

        init(from decoder: any Decoder) throws {
            version = try decoder.container(keyedBy: CodingKeys.self).decode(Int.self, forKey: .version)
            // Before the rest, which a newer version may have changed.
            guard version <= SharedItem.version else { throw SharedItemError.newerVersion }
            guard version >= 1 else { throw SharedItemError.damaged }
            item = try SharedItem(from: decoder)
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(version, forKey: .version)
            try item.encode(to: encoder)
        }
    }

    /// The file's contents. Throws when `init(data:)` would refuse them.
    func data() throws -> Data {
        try check()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(File(item: self))
        guard data.count <= Self.maxBytes else { throw SharedItemError.tooManyItems }
        return data
    }

    /// Reads and checks a file. It can come from anyone, so nothing in it is
    /// trusted.
    init(data: Data) throws {
        guard data.count <= Self.maxBytes else { throw SharedItemError.damaged }
        do {
            self = try JSONDecoder().decode(File.self, from: data).item
            try check()
        } catch SharedItemError.newerVersion {
            throw SharedItemError.newerVersion
        } catch {
            // The details would mean nothing to the person opening it.
            throw SharedItemError.damaged
        }
    }
}

extension SharedItem: Codable {
    private enum CodingKeys: String, CodingKey { case food, meal, recipe }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let food = try container.decodeIfPresent(SharedFood.self, forKey: .food) {
            self = .food(food)
        } else if let meal = try container.decodeIfPresent(SharedGroup.self, forKey: .meal) {
            guard !meal.isRecipe else { throw SharedItemError.damaged }
            self = .group(meal)
        } else {
            let recipe = try container.decode(SharedGroup.self, forKey: .recipe)
            guard recipe.isRecipe else { throw SharedItemError.damaged }
            self = .group(recipe)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .food(let food): try container.encode(food, forKey: .food)
        case .group(let group): try container.encode(group, forKey: group.isRecipe ? .recipe : .meal)
        }
    }
}

extension SharedEntry: Codable {
    private enum CodingKeys: String, CodingKey { case quantity, unit, portion }

    /// The item's `food` or `recipe` key is next to the amount's.
    ///
    /// The deepest one allowed is in a meal's recipe, at `meal`, `items`, 0,
    /// `recipe`, `items`, 0. Anything deeper is refused here and not in
    /// `check`, because reading many levels would crash first.
    init(from decoder: any Decoder) throws {
        guard decoder.codingPath.count <= 6 else { throw SharedItemError.damaged }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        quantity = try container.decode(Double.self, forKey: .quantity)
        unit = try container.decode(String.self, forKey: .unit)
        portion = try container.decodeIfPresent(String.self, forKey: .portion)
        item = try SharedItem(from: decoder)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(quantity, forKey: .quantity)
        try container.encode(unit, forKey: .unit)
        try container.encodeIfPresent(portion, forKey: .portion)
        try item.encode(to: encoder)
    }
}

// MARK: Checks

extension SharedItem {
    /// The same checks when making a file as when reading one, so that Trim
    /// never makes a file that it would refuse.
    private func check() throws {
        var itemCount = 0
        switch self {
        case .food(let food): try food.check()
        case .group(let group): try group.check(itemCount: &itemCount)
        }
    }

    fileprivate static func isAllowed(_ text: String?) -> Bool {
        (text?.count ?? 0) <= maxTextLength
    }

    fileprivate static func isAllowed(name: String) -> Bool {
        !name.trimmed.isEmpty && isAllowed(name)
    }

    /// False for NaN too.
    fileprivate static func isAllowed(_ value: Double) -> Bool {
        value >= 0 && value <= maxValue
    }

    fileprivate static func isAllowed(_ values: Nutrients) -> Bool {
        isAllowed(values.kcal)
            && Nutrients.optionalKeyPaths.allSatisfy { values[keyPath: $0].map(isAllowed) ?? true }
    }
}

extension SharedFood {
    fileprivate func check() throws {
        guard SharedItem.isAllowed(name: name), SharedItem.isAllowed(brand), SharedItem.isAllowed(servingLabel),
              SharedItem.isAllowed(nutrients),
              barcode.map({ $0.utf8.count == 13 && $0.utf8.allSatisfy { (48...57).contains($0) } }) ?? true,
              portions.allSatisfy({
                  SharedItem.isAllowed(name: $0.label) && $0.amount > 0 && SharedItem.isAllowed($0.amount)
              })
        else { throw SharedItemError.notAllowed(name: name) }
    }
}

extension SharedGroup {
    fileprivate func check(itemCount: inout Int) throws {
        guard SharedItem.isAllowed(name: name) else { throw SharedItemError.notAllowed(name: name) }
        guard !items.isEmpty else { throw SharedItemError.empty(name: name) }
        for entry in items {
            itemCount += 1
            guard itemCount <= SharedItem.maxItems else { throw SharedItemError.tooManyItems }
            switch entry.item {
            case .food(let food):
                try food.check()
            case .group(let group):
                // Only a recipe can be an item, and only of a meal.
                guard group.isRecipe, !isRecipe else { throw SharedItemError.damaged }
                try group.check(itemCount: &itemCount)
            }
            guard entry.quantity > 0, SharedItem.isAllowed(entry.quantity) else {
                throw SharedItemError.notAllowed(name: entry.item.name)
            }
            guard let totals = entry.totals else {
                throw SharedItemError.unavailable(name: entry.item.name, group: name)
            }
            guard SharedItem.isAllowed(totals) else { throw SharedItemError.notAllowed(name: entry.item.name) }
        }
        // Tiny servings make the values of one serving huge.
        if let servings {
            guard servings > 0, SharedItem.isAllowed(servings) else { throw SharedItemError.notAllowed(name: name) }
        }
        guard SharedItem.isAllowed(nutrients) else { throw SharedItemError.notAllowed(name: name) }
    }
}

// MARK: Values

extension SharedGroup {
    /// A meal's total, or one serving of a recipe.
    var nutrients: Nutrients {
        RecipeMath.perServing(ingredients: items.compactMap(\.totals), servings: servings ?? 1)
    }
}

extension SharedEntry {
    /// The unit, with the food's amount for a portion. Nil when it doesn't
    /// fit the food.
    var amountUnit: AmountUnit? {
        let wanted: AmountUnit
        switch unit {
        case "base": wanted = .base
        case "portion": wanted = .portion(label: portion ?? "", amount: 0)
        case "serving": wanted = .serving
        default: return nil
        }
        switch item {
        case .food(let food):
            return AmountMath.resolve(
                unit: wanted, itemBasis: food.basis, foodBasis: food.basis, portions: food.portions)
        case .group:
            return wanted == .serving ? .serving : nil
        }
    }

    /// The values for the amount; nil when the unit doesn't fit the food.
    var totals: Nutrients? {
        guard let amountUnit else { return nil }
        switch item {
        case .food(let food):
            return food.nutrients.scaled(
                by: AmountMath.factor(unit: amountUnit, quantity: quantity, basis: food.basis))
        case .group(let group):
            return group.nutrients.scaled(by: quantity)
        }
    }

    /// "250 g", "1.5 × 1 medium" or "2 × serving".
    var amountText: String {
        let count = Format.decimal(quantity)
        switch (amountUnit, item) {
        case (.base, .food(let food)): return "\(count) \(food.basis.baseUnitLabel ?? "")"
        case (.portion(let label, _), _): return "\(count) × \(label)"
        case (_, .food(let food)): return "\(count) × \(food.servingLabel ?? "serving")"
        case (_, .group): return "\(count) × serving"
        }
    }
}

extension SharedItem {
    /// "Food", "Meal" or "Recipe".
    var kind: String {
        switch self {
        case .food: "Food"
        case .group(let group): group.isRecipe ? "Recipe" : "Meal"
        }
    }

    /// What `nutrients` are for: "100 g", "1 bar", "1 serving" or "the whole
    /// meal".
    var nutrientsBasis: String {
        switch self {
        case .food(let food): food.basis.baseUnitLabel.map { "100 \($0)" } ?? food.servingLabel ?? "1 serving"
        case .group(let group): group.isRecipe ? "1 serving" : "the whole meal"
        }
    }

    var nutrients: Nutrients {
        switch self {
        case .food(let food): food.nutrients
        case .group(let group): group.nutrients
        }
    }

    /// A meal's items or a recipe's ingredients.
    var items: [SharedEntry] {
        switch self {
        case .food: []
        case .group(let group): group.items
        }
    }
}
