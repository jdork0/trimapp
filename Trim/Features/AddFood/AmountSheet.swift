import GRDBQuery
import SwiftUI

/// The quantity and unit for a log entry or a meal item. Pushed in the add
/// flow, or shown as its own sheet to edit an entry or a meal item.
struct AmountSheet: View {
    enum Mode: Hashable {
        /// Log a saved food, or add it to a meal.
        case logSaved(foodID: Int64, destination: AddFoodSheet.Destination)
        /// Save a CNF food, then log it or add it to a meal.
        case logNewCNF(CNFFood, destination: AddFoodSheet.Destination)
        /// Change an existing entry's amount or meal.
        case edit(entryID: Int64)
        /// Change a meal item's amount.
        case editMealItem(itemID: Int64)
    }

    let mode: Mode
    /// Called after saving, to close the whole flow, and by Cancel in edit mode.
    let onDone: () -> Void
    /// Opens an already-saved food instead, after a duplicate CNF save.
    var onOpenSaved: ((Int64) -> Void)?
    /// Lets the user change the day and meal in `logSaved`. Nil when they
    /// were chosen before this screen opened.
    var targetPicker: LogTargetPicker?

    var body: some View {
        switch mode {
        case .logSaved(let foodID, let destination):
            SavedFoodAmountView(
                foodID: foodID, destination: destination, targetPicker: targetPicker, onDone: onDone)
        case .logNewCNF(let food, let destination):
            NewCNFAmountView(food: food, destination: destination, onDone: onDone, onOpenSaved: onOpenSaved)
        case .edit(let entryID):
            EditEntryAmountView(entryID: entryID, onDone: onDone)
        case .editMealItem(let itemID):
            EditMealItemAmountView(itemID: itemID, onDone: onDone)
        }
    }
}

// MARK: - Shared fields

/// The quantity field, the unit picker and the live preview.
private struct AmountFields: View {
    @Binding var quantity: String
    @Binding var unit: AmountUnit
    let units: [AmountUnit]
    let basis: Basis
    let servingLabel: String?
    /// The values the amount multiplies: per 100 base units, or per serving.
    let nutrients: Nutrients
    @FocusState private var focused: Bool

    var body: some View {
        Section {
            HStack {
                TextField("Amount", text: $quantity)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .font(.title3)
                Picker("Unit", selection: $unit) {
                    ForEach(units, id: \.self) { unit in
                        Text(Format.unitName(unit, basis: basis, servingLabel: servingLabel)).tag(unit)
                    }
                }
                .labelsHidden()
            }
        }
        .onAppear { focused = true }

        Section("This amount") {
            if let totals = Self.totals(quantity: quantity, unit: unit, units: units, basis: basis, nutrients: nutrients) {
                LabeledContent("Calories", value: "\(Format.kcal(totals.kcal)) kcal")
                LabeledContent("Macros (g)", value: Format.macros(totals))
            } else {
                Text("Enter an amount above 0.").foregroundStyle(.secondary)
            }
        }
    }

    static func quantityValue(_ text: String) -> Double? {
        guard let value = Format.parse(text), value > 0 else { return nil }
        return value
    }

    static func totals(quantity: String, unit: AmountUnit, units: [AmountUnit], basis: Basis, nutrients: Nutrients) -> Nutrients? {
        guard let value = quantityValue(quantity), units.contains(unit) else { return nil }
        return nutrients.scaled(by: AmountMath.factor(unit: unit, quantity: value, basis: basis))
    }
}

/// The food's name, brand and what its values are per.
private struct FoodHeader: View {
    let name: String
    let brand: String?
    let basis: Basis
    let servingLabel: String?
    let nutrients: Nutrients

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline)
                if let brand {
                    Text(brand).foregroundStyle(.secondary)
                }
                Text("\(Format.kcal(nutrients.kcal)) kcal per \(Format.basisText(basis: basis, servingLabel: servingLabel))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Log a saved food

private struct SavedFoodAmountView: View {
    @Environment(\.appDatabase) private var database
    @Query<FoodDetailRequest> private var detail: FoodDetail?
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var quantity = ""
    @State private var unit: AmountUnit = .base
    @State private var didPrefill = false
    @State private var alert: AlertMessage?

    let foodID: Int64
    let destination: AddFoodSheet.Destination
    let targetPicker: LogTargetPicker?
    let onDone: () -> Void

    init(
        foodID: Int64, destination: AddFoodSheet.Destination, targetPicker: LogTargetPicker?,
        onDone: @escaping () -> Void
    ) {
        self.foodID = foodID
        self.destination = destination
        self.targetPicker = targetPicker
        self.onDone = onDone
        _detail = Query(constant: FoodDetailRequest(foodID: foodID))
    }

    var body: some View {
        ThemedForm {
            if let detail, didPrefill {
                let units = AmountMath.availableUnits(basis: detail.food.basis, portions: detail.portionValues)
                FoodHeader(
                    name: detail.food.name, brand: detail.food.brand, basis: detail.food.basis,
                    servingLabel: detail.food.servingLabel, nutrients: detail.food.nutrients)
                // Above the amount, so the keypad doesn't cover it.
                targetPicker
                AmountFields(
                    quantity: $quantity, unit: $unit, units: units, basis: detail.food.basis,
                    servingLabel: detail.food.servingLabel, nutrients: detail.food.nutrients)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Add to \(destination.title(slots: slots))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add", action: save).disabled(!canSave)
            }
        }
        .onChange(of: detail, initial: true) { _, detail in
            prefill(detail)
        }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    private var canSave: Bool {
        guard let detail, AmountFields.quantityValue(quantity) != nil else { return false }
        return AmountMath.availableUnits(basis: detail.food.basis, portions: detail.portionValues).contains(unit)
    }

    /// Fills in the last amount used, once, with the food as it is now.
    private func prefill(_ detail: FoodDetail?) {
        guard let detail, !didPrefill else { return }
        let lastUse = try? database.lastUse(foodID: foodID)
        let start = AmountMath.prefill(lastUse: lastUse, basis: detail.food.basis, portions: detail.portionValues)
        quantity = Format.editable(start.quantity)
        unit = start.unit
        didPrefill = true
    }

    private func save() {
        guard let value = AmountFields.quantityValue(quantity) else { return }
        do {
            try database.add(foodID: foodID, to: destination, quantity: value, unit: unit)
            onDone()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

// MARK: - Save and log a CNF food

private struct NewCNFAmountView: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.cnfDatabase) private var cnf
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var name: String
    @State private var draft: FoodDraft?
    @State private var quantity = ""
    @State private var unit: AmountUnit = .base
    @State private var alert: AlertMessage?
    @State private var duplicateID: Int64?

    let food: CNFFood
    let destination: AddFoodSheet.Destination
    let onDone: () -> Void
    let onOpenSaved: ((Int64) -> Void)?

    init(
        food: CNFFood, destination: AddFoodSheet.Destination, onDone: @escaping () -> Void,
        onOpenSaved: ((Int64) -> Void)?
    ) {
        self.food = food
        self.destination = destination
        self.onDone = onDone
        self.onOpenSaved = onOpenSaved
        _name = State(initialValue: FoodRanking.suggestedShortName(cnfName: food.name))
    }

    var body: some View {
        ThemedForm {
            Section {
                TextField("Name", text: $name)
            } header: {
                Text("Name")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(food.name)
                    Text(sourceHint)
                }
            }
            if let draft {
                AmountFields(
                    quantity: $quantity, unit: $unit,
                    units: AmountMath.availableUnits(basis: draft.basis, portions: draft.portions),
                    basis: draft.basis, servingLabel: nil, nutrients: draft.per100OrServing)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Add to \(destination.title(slots: slots))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add", action: save)
                    .disabled(draft == nil || name.trimmed.isEmpty || AmountFields.quantityValue(quantity) == nil)
            }
        }
        .task { load() }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        .alert("This food is already saved", isPresented: Binding(
            get: { duplicateID != nil }, set: { if !$0 { duplicateID = nil } })
        ) {
            if let onOpenSaved, let duplicateID {
                Button("Open saved food") { onOpenSaved(duplicateID) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// Where to change the values: a CNF food is kept under Logged foods,
    /// whether it was logged or added to a meal or recipe.
    private var sourceHint: String {
        "To change these values or add portions, open it from Foods › Logged foods after adding it."
    }

    private func load() {
        guard draft == nil else { return }
        let measures = (try? cnf?.measures(foodID: food.id)) ?? []
        let made = CNFMapper.draft(food: food, measures: measures, shortName: name)
        let start = AmountMath.prefill(lastUse: nil, basis: made.basis, portions: made.portions)
        quantity = Format.decimal(start.quantity)
        unit = start.unit
        draft = made
    }

    private func save() {
        guard var draft, let value = AmountFields.quantityValue(quantity) else { return }
        draft.name = name.trimmed
        do {
            let saved = try database.saveFood(draft, id: nil)
            try database.add(foodID: saved.id!, to: destination, quantity: value, unit: unit)
            onDone()
        } catch AppDatabaseError.duplicate(let existingID) {
            duplicateID = existingID
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

// MARK: - Edit an entry's amount

private struct EditEntryAmountView: View {
    @Environment(\.appDatabase) private var database
    @State private var entry: LogEntry?
    @State private var units: [AmountUnit] = []
    @State private var quantity = ""
    @State private var unit: AmountUnit = .base
    @State private var slot: Slot = .breakfast
    @State private var alert: AlertMessage?

    let entryID: Int64
    let onDone: () -> Void

    var body: some View {
        ThemedForm {
            if let entry {
                FoodHeader(
                    name: entry.name, brand: entry.brand, basis: entry.basis,
                    servingLabel: entry.servingLabel, nutrients: entry.nutrients)
                AmountFields(
                    quantity: $quantity, unit: $unit, units: units, basis: entry.basis,
                    servingLabel: entry.servingLabel, nutrients: entry.nutrients)
                Section {
                    MealPicker(slot: $slot)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Edit entry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onDone)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(entry == nil || AmountFields.quantityValue(quantity) == nil || !units.contains(unit))
            }
        }
        .task { load() }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    private func load() {
        guard entry == nil else { return }
        do {
            let loaded = try database.entry(id: entryID)
            units = try database.editUnits(entryID: entryID)
            quantity = Format.editable(loaded.quantity)
            unit = loaded.amountUnit
            slot = loaded.slot
            entry = loaded
        } catch {
            alert = AlertMessage(error: error)
        }
    }

    private func save() {
        guard let value = AmountFields.quantityValue(quantity) else { return }
        do {
            try database.updateEntry(id: entryID, quantity: value, unit: unit, slot: slot)
            onDone()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

// MARK: - Edit a meal item's amount

/// Opens with the item's amount in the unit it resolves to now. When the
/// item is unavailable (its food changed since), it opens with the food's
/// default amount instead and says so.
private struct EditMealItemAmountView: View {
    @Environment(\.appDatabase) private var database
    @State private var detail: FoodDetail?
    @State private var quantity = ""
    @State private var unit: AmountUnit = .base
    @State private var wasReset = false
    @State private var alert: AlertMessage?

    let itemID: Int64
    let onDone: () -> Void

    var body: some View {
        ThemedForm {
            if let detail {
                let units = AmountMath.availableUnits(basis: detail.food.basis, portions: detail.portionValues)
                FoodHeader(
                    name: detail.food.name, brand: detail.food.brand, basis: detail.food.basis,
                    servingLabel: detail.food.servingLabel, nutrients: detail.food.nutrients)
                if wasReset {
                    Section {
                        Label(
                            "The amount was reset: \(detail.food.name) changed since this amount was chosen.",
                            systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                AmountFields(
                    quantity: $quantity, unit: $unit, units: units, basis: detail.food.basis,
                    servingLabel: detail.food.servingLabel, nutrients: detail.food.nutrients)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Edit item")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onDone)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(!canSave)
            }
        }
        .task { load() }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    private var canSave: Bool {
        guard let detail, AmountFields.quantityValue(quantity) != nil else { return false }
        return AmountMath.availableUnits(basis: detail.food.basis, portions: detail.portionValues).contains(unit)
    }

    private func load() {
        guard detail == nil else { return }
        do {
            let (item, loaded) = try database.mealItem(id: itemID)
            if let resolved = AmountMath.resolve(
                unit: item.amountUnit, itemBasis: item.basis, foodBasis: loaded.food.basis,
                portions: loaded.portionValues) {
                quantity = Format.editable(item.quantity)
                unit = resolved
            } else {
                let start = AmountMath.prefill(lastUse: nil, basis: loaded.food.basis, portions: loaded.portionValues)
                quantity = Format.decimal(start.quantity)
                unit = start.unit
                wasReset = true
            }
            detail = loaded
        } catch {
            alert = AlertMessage(error: error)
        }
    }

    private func save() {
        guard let value = AmountFields.quantityValue(quantity) else { return }
        do {
            try database.updateMealItem(id: itemID, quantity: value, unit: unit)
            onDone()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

private extension AppDatabase {
    /// Logs the food, or adds it to the meal, as the destination says.
    func add(foodID: Int64, to destination: AddFoodSheet.Destination, quantity: Double, unit: AmountUnit) throws {
        switch destination {
        case .log(let date, let slot):
            try logFood(foodID: foodID, date: date, slot: slot, quantity: quantity, unit: unit)
        case .meal(let mealID, _, _):
            try addMealItem(mealID: mealID, foodID: foodID, quantity: quantity, unit: unit)
        }
    }
}
