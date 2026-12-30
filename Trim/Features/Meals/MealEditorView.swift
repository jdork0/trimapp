import GRDBQuery
import SwiftUI

/// One saved meal or recipe, from the Foods tab: its name, its items (tap to
/// change the amount, swipe to delete, Edit to reorder), "Add item" through
/// the food picker, "Log…", and "Delete meal". Every change is saved as it's made;
/// Done saves the name and goes back, for a new meal as for an old one.
///
/// A recipe calls its items ingredients, and also has its servings, the
/// values of one serving and "Duplicate recipe…". A meal has "Create recipe…".
struct MealEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Environment(\.editMode) private var editMode
    @Query<MealDetailRequest> private var detail: MealDetail?
    @State private var name = ""
    @State private var didLoadName = false
    @State private var isAdding = false
    @State private var isLogging = false
    @State private var shareFile: ShareFile?
    @State private var editingItemID: Int64?
    @State private var isConfirmingDelete = false
    /// The number of meals that deleting this recipe removes it from.
    @State private var deleteMealCount = 0
    /// Whether deleting this recipe removes it from an everyday list.
    @State private var deleteIsEveryday = false
    @State private var servingsText = ""
    @FocusState private var isEditingServings: Bool
    @State private var isNamingRecipe = false
    @State private var recipeName = ""
    @State private var alert: AlertMessage?

    let mealID: Int64
    /// Opens the recipe made by "Create recipe…" or "Duplicate recipe…".
    let onOpenRecipe: (Int64) -> Void

    private var isRecipe: Bool { detail?.meal.isRecipe == true }
    private var kind: String { isRecipe ? "recipe" : "meal" }

    init(mealID: Int64, onOpenRecipe: @escaping (Int64) -> Void) {
        self.mealID = mealID
        self.onOpenRecipe = onOpenRecipe
        _detail = Query(constant: MealDetailRequest(mealID: mealID))
    }

    var body: some View {
        ThemedList {
            if let detail {
                Section {
                    Button("Log…", action: log).disabled(!canLog(detail))
                    Button("Share…", action: share).disabled(!canShare(detail))
                }

                Section("Name") {
                    TextField("Name", text: $name)
                        .onSubmit { saveName() }
                        .submitLabel(.done)
                }

                Section {
                    if detail.items.isEmpty {
                        Text(isRecipe ? "No ingredients yet." : "No items yet.").foregroundStyle(.secondary)
                    }
                    ForEach(detail.items) { item in
                        Button { editingItemID = item.id } label: {
                            MealItemRow(item: item)
                        }
                        .foregroundStyle(.primary)
                    }
                    .onDelete { offsets in
                        perform {
                            for index in offsets { try database.deleteMealItem(id: detail.items[index].id) }
                        }
                    }
                    .onMove { source, destination in
                        var ids = detail.items.map(\.id)
                        ids.move(fromOffsets: source, toOffset: destination)
                        perform { try database.reorderMealItems(mealID: mealID, ids: ids) }
                    }
                    Button { isAdding = true } label: {
                        Label(isRecipe ? "Add ingredient" : "Add item", systemImage: "plus")
                    }
                } header: {
                    // Edit lives here, not in the toolbar: while reordering
                    // its label is "Done", next to the toolbar's Done.
                    HStack {
                        Text(isRecipe ? "Ingredients" : "Items")
                        Spacer()
                        if !detail.items.isEmpty {
                            EditButton().textCase(nil)
                        }
                    }
                } footer: {
                    if !detail.items.isEmpty {
                        Text("\(Format.kcal(detail.totalKcal))\(detail.isPartial ? "+" : "") kcal in total"
                             + (detail.isPartial ? ". " + partialNote(detail) : ""))
                    }
                }

                if let food = detail.recipeFood {
                    servingsSection
                    if !detail.items.isEmpty {
                        perServingSection(food, detail: detail)
                    }
                    Section {
                        Button("Duplicate recipe…", action: duplicate)
                            .disabled(!canLog(detail))
                    } footer: {
                        Text("Copies these ingredients and servings into a new recipe. This one stays.")
                    }
                } else {
                    Section {
                        Button("Create recipe…") {
                            recipeName = name.trimmed
                            isNamingRecipe = true
                        }
                        .disabled(detail.items.isEmpty)
                    } footer: {
                        Text("Copies these items into a recipe, which is logged by the serving. The meal stays.")
                    }
                }

                Section {
                    Button("Delete \(kind)", role: .destructive) { askToDelete(detail) }
                }
            } else if didLoadName {
                Text("This was deleted.").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(detail?.meal.name ?? "Meal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if editMode?.wrappedValue.isEditing != true {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        saveName()
                        saveServings()
                        dismiss()
                    }
                }
            }
        }
        .onChange(of: detail?.meal.name, initial: true) { _, loaded in
            if let loaded, !didLoadName {
                name = loaded
                servingsText = detail?.meal.servings.map { Format.editable($0) } ?? ""
                didLoadName = true
            }
        }
        .onChange(of: isEditingServings) { _, isEditing in
            if !isEditing { saveServings() }
        }
        .onDisappear {
            saveName()
            saveServings()
        }
        .sheet(isPresented: $isAdding) {
            AddFoodSheet(destination: .meal(id: mealID, name: detail?.meal.name ?? name, isRecipe: isRecipe), onDone: { isAdding = false })
        }
        .sheet(isPresented: $isLogging) {
            // A recipe is logged by the serving, as its linked food.
            LogItemSheet(
                item: detail?.meal.recipeFoodId.map { .food(id: $0) } ?? .meal(id: mealID), today: appState.today)
        }
        .shareSheet($shareFile)
        .sheet(item: Binding(
            get: { editingItemID.map(ItemID.init) },
            set: { editingItemID = $0?.id })
        ) { item in
            NavigationStack {
                AmountSheet(mode: .editMealItem(itemID: item.id), onDone: { editingItemID = nil })
            }
        }
        .confirmationDialog(
            "Delete “\(detail?.meal.name ?? "")”? Entries already logged stay." + Format.removedFromMeals(deleteMealCount, everyday: deleteIsEveryday),
            isPresented: $isConfirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete \(kind)", role: .destructive) {
                perform {
                    try database.deleteMeal(id: mealID)
                    dismiss()
                }
            }
        }
        .alert(isRecipe ? "Duplicate recipe" : "New recipe", isPresented: $isNamingRecipe) {
            TextField("Name", text: $recipeName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                perform {
                    let recipe = try database.createRecipe(name: recipeName, fromMealID: mealID)
                    if let id = recipe.id { onOpenRecipe(id) }
                }
            }
        } message: {
            Text(isRecipe
                 ? "It starts with the same ingredients and servings."
                 : "Then enter how many servings it makes.")
        }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    /// A meal needs every item available. A recipe needs ingredients and
    /// valid servings; with an unavailable ingredient it keeps its last values.
    /// Also gates "Duplicate recipe…", which refuses unavailable ingredients
    /// when it creates the copy.
    private func canLog(_ detail: MealDetail) -> Bool {
        guard editMode?.wrappedValue.isEditing != true else { return false }
        guard detail.meal.isRecipe else { return detail.canLog }
        return !detail.items.isEmpty && Self.servings(servingsText) != nil
    }

    /// Saves what is still being typed first, because logging uses the
    /// stored name and values.
    private func log() {
        if saveName(), saveServings() { isLogging = true }
    }

    /// Stricter than `canLog` for a recipe: one with an unavailable ingredient
    /// can be logged with its last values, but can't be worked out again on
    /// another phone.
    private func canShare(_ detail: MealDetail) -> Bool {
        canLog(detail) && detail.canLog
    }

    /// Saves what is still being typed first, because the file has the stored
    /// name and values.
    private func share() {
        guard saveName(), saveServings() else { return }
        do {
            shareFile = try ShareFile(database.sharedItem(mealID: mealID))
        } catch {
            alert = AlertMessage(title: "Couldn't share", error: error)
        }
    }

    /// Saves what is still being typed first, because the copy takes the
    /// stored name and servings, then asks for the copy's name. It also
    /// releases the servings field, which would otherwise take the focus
    /// back, with the keypad, when the user comes back from the copy.
    private func duplicate() {
        guard saveName(), saveServings() else { return }
        isEditingServings = false
        recipeName = name.trimmed + " copy"
        isNamingRecipe = true
    }

    /// The servings field. It is saved when the user leaves it, not while
    /// typing: deleting "12" passes through "1".
    private var servingsSection: some View {
        Section {
            LabeledContent("Servings") {
                TextField("Servings", text: $servingsText)
                    .focused($isEditingServings)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
        } footer: {
            if Self.servings(servingsText) == nil {
                Text("Enter a number above 0.").foregroundStyle(.red)
            } else {
                Text("How many servings all the ingredients make.")
            }
        }
    }

    private static func servings(_ text: String) -> Double? {
        guard let value = Format.parse(text), value > 0, value.isFinite else { return nil }
        return value
    }

    /// Saves changed, valid servings. Other text puts the stored number back.
    /// False when the servings typed weren't saved; true with nothing to save.
    @discardableResult
    private func saveServings() -> Bool {
        guard let stored = detail?.meal.servings, servingsText != Format.editable(stored) else { return true }
        guard let servings = Self.servings(servingsText) else {
            servingsText = Format.editable(stored)
            return false
        }
        return perform { try database.setServings(mealID: mealID, servings: servings) }
    }

    /// The values for the servings typed so far, or the stored ones when they
    /// can't be worked out.
    private func perServing(_ food: Food, detail: MealDetail) -> Nutrients {
        guard detail.canLog, let servings = Self.servings(servingsText) else { return food.nutrients }
        return RecipeMath.perServing(ingredients: detail.items.compactMap(\.totals), servings: servings)
    }

    private func perServingSection(_ food: Food, detail: MealDetail) -> some View {
        Section {
            let values = perServing(food, detail: detail)
            LabeledContent("Calories", value: "\(Format.kcal(values.kcal)) kcal")
            LabeledContent("Macros (g)", value: Format.macros(values))
        } header: {
            Text("Per serving")
        } footer: {
            // Since v8 a missing ingredient value adds 0 (`RecipeMath`), so
            // "?" appears only when no ingredient gives that macro.
            let values = perServing(food, detail: detail)
            let missing = detail.items.filter(\.hasUnknownMacro).map(\.food.name)
            if detail.isPartial {
                Text("These values are from before an ingredient changed. Fix the one marked ⚠︎ to update them.")
            } else if values.protein == nil || values.fat == nil || values.carbs == nil {
                Text("“?” is unknown, because no ingredient gives it.")
            } else if !missing.isEmpty {
                Text("Missing values count as 0. Not every macro is given for \(missing.formatted(.list(type: .and))).")
            }
        }
    }

    /// How to fix the items marked ⚠︎. An empty recipe is fixed in the
    /// recipe, not by tapping the item.
    private func partialNote(_ detail: MealDetail) -> String {
        if let empty = detail.items.first(where: \.isEmptyRecipe) {
            return AppDatabaseError.recipeEmpty(name: empty.food.name).localizedDescription
        }
        return "Items marked ⚠︎ no longer fit their food: tap one to fix it."
    }

    private func askToDelete(_ detail: MealDetail) {
        deleteMealCount = detail.meal.recipeFoodId.flatMap { try? database.mealCount(usingFoodID: $0) } ?? 0
        deleteIsEveryday = detail.meal.recipeFoodId.flatMap { try? database.isInEverydayMeal(foodID: $0) } ?? false
        isConfirmingDelete = true
    }

    /// Saves a changed, non-empty name. An empty name puts the old one back.
    /// False only when saving failed.
    @discardableResult
    private func saveName() -> Bool {
        guard let current = detail?.meal.name, name.trimmed != current else { return true }
        guard !name.trimmed.isEmpty else {
            name = current
            return true
        }
        return perform { try database.renameMeal(id: mealID, name: name) }
    }

    /// Shows an alert and returns false when `action` fails.
    @discardableResult
    private func perform(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            return true
        } catch {
            alert = AlertMessage(error: error)
            return false
        }
    }

    private struct ItemID: Identifiable {
        let id: Int64
    }
}

/// A meal item: the food, its amount, and its kcal, or a warning when it no
/// longer fits its food or is a recipe with no ingredients.
struct MealItemRow: View {
    let item: MealItemDetail

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.food.name)
                Text([item.food.brand, item.amountText].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let totals = item.totals {
                Text(Format.kcal(totals.kcal)).monospacedDigit()
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel(item.isEmptyRecipe ? "Has no ingredients" : "No longer fits the saved food")
            }
        }
        .contentShape(Rectangle())
    }
}

/// A meal in a list: its name, item count and kcal, marked when it can't be
/// logged.
struct MealRow: View {
    let meal: MealDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(meal.meal.name)
                if meal.isPartial {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("An item needs fixing")
                }
            }
            Text(detailText).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var detailText: String {
        let count = meal.items.count == 1 ? "1 item" : "\(meal.items.count) items"
        guard !meal.items.isEmpty else { return "No items" }
        return "\(count) · \(Format.kcal(meal.totalKcal))\(meal.isPartial ? "+" : "") kcal"
    }
}

/// A recipe in a list: its name, servings and kcal per serving, marked when
/// an ingredient no longer fits its food.
struct RecipeRow: View {
    let recipe: MealDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(recipe.meal.name)
                if recipe.isPartial {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("An ingredient needs fixing")
                }
            }
            Text(detailText).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var detailText: String {
        guard !recipe.items.isEmpty, let servings = recipe.meal.servings, let food = recipe.recipeFood else {
            return "No ingredients"
        }
        let count = servings == 1 ? "1 serving" : "\(Format.editable(servings)) servings"
        return "\(count) · \(Format.kcal(food.kcal)) kcal / serving"
    }
}

extension Format {
    /// Added to a delete confirmation when saved meals or everyday lists lose
    /// the deleted food.
    static func removedFromMeals(_ count: Int, everyday: Bool) -> String {
        let meals = count == 1 ? "1 meal" : "\(count) meals"
        return switch (count > 0, everyday) {
        case (false, false): ""
        case (true, false): " Also removed from \(meals)."
        case (false, true): " Also removed from your everyday meals."
        case (true, true): " Also removed from \(meals) and your everyday meals."
        }
    }
}

extension MealItemDetail {
    /// True when the food doesn't give protein, fat or carbs.
    var hasUnknownMacro: Bool {
        food.protein == nil || food.fat == nil || food.carbs == nil
    }

    /// The stored amount: "250 g", "1.5 × 1 medium", "2 × 1 bar".
    var amountText: String {
        let quantity = Format.decimal(item.quantity)
        return switch item.amountUnit {
        case .base: "\(quantity) \(item.basis.baseUnitLabel ?? "")"
        case .portion(let label, _): "\(quantity) × \(label)"
        case .serving: "\(quantity) × \(food.servingLabel ?? "serving")"
        }
    }
}
