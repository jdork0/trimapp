import GRDBQuery
import SwiftUI

/// Opens a meal or a recipe in the Foods tab. Its own type, so it doesn't collide with
/// the foods' `Int64` values.
private struct MealRoute: Hashable {
    let id: Int64
}

/// Opens the manual food form to create a food in the Foods tab.
private struct NewFoodRoute: Hashable {}

/// Opens Logged foods: those the Foods tab doesn't list.
private struct LoggedFoodsRoute: Hashable {}

/// The part of the Foods tab shown when not searching.
private enum FoodsSegment: Hashable, CaseIterable {
    case foods, meals, recipes

    var title: String {
        switch self {
        case .foods: "Foods"
        case .meals: "Meals"
        case .recipes: "Recipes"
        }
    }
}

/// The Foods tab: a picker for the listed foods (with a row for Logged
/// foods), the saved meals or the recipes. A search covers all three. Foods
/// can be edited, deleted and moved.
struct SavedFoodsView: View {
    @Environment(\.appDatabase) private var database
    @State private var query = ""
    @State private var segment = FoodsSegment.foods
    @State private var path = NavigationPath()
    @State private var isNamingMeal = false
    @State private var isNamingRecipe = false
    /// The name typed for a new meal or recipe.
    @State private var newName = ""
    @State private var alert: AlertMessage?

    var body: some View {
        NavigationStack(path: $path) {
            SavedFoodsList(query: query, segment: $segment)
                .searchable(text: $query, prompt: "Search foods, meals and recipes")
                .autocorrectionDisabled()
                .navigationTitle("Foods")
                .navigationDestination(for: Int64.self) { FoodEditScreen(foodID: $0) }
                .navigationDestination(for: LoggedFoodsRoute.self) { _ in LoggedFoodsList() }
                .navigationDestination(for: MealRoute.self) { route in
                    MealEditorView(mealID: route.id, onOpenRecipe: { path.append(MealRoute(id: $0)) })
                }
                .navigationDestination(for: NewFoodRoute.self) { _ in
                    FoodFormView(
                        model: FoodFormModel(),
                        onSaved: { _ in path.removeLast() },
                        // A duplicate barcode opens the food already saved.
                        onOpenSaved: { id in
                            path.removeLast()
                            path.append(id)
                        })
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        // Each item shows its segment, where the new item
                        // appears on coming back.
                        Menu {
                            Button("New food", systemImage: "carrot") {
                                segment = .foods
                                path.append(NewFoodRoute())
                            }
                            Button("New meal", systemImage: "fork.knife") {
                                segment = .meals
                                newName = ""
                                isNamingMeal = true
                            }
                            Button("New recipe", systemImage: "frying.pan") {
                                segment = .recipes
                                newName = ""
                                isNamingRecipe = true
                            }
                        } label: {
                            Image(systemName: "plus").accessibilityLabel("New food, meal or recipe")
                        }
                    }
                }
                .alert("New meal", isPresented: $isNamingMeal) {
                    TextField("Name", text: $newName)
                    Button("Cancel", role: .cancel) {}
                    Button("Create") { create(database.createMeal) }
                } message: {
                    Text("Then add its foods.")
                }
                .alert("New recipe", isPresented: $isNamingRecipe) {
                    TextField("Name", text: $newName)
                    Button("Cancel", role: .cancel) {}
                    Button("Create") { create(database.createRecipe(name:)) }
                } message: {
                    Text("Then add its ingredients and how many servings it makes.")
                }
                .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        }
    }

    /// Creates a meal or a recipe with the typed name, and opens it.
    private func create(_ insert: (String) throws -> Meal) {
        do {
            let meal = try insert(newName)
            if let id = meal.id { path.append(MealRoute(id: id)) }
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

private struct SavedFoodsList: View {
    @Query<SavedFoodsListRequest> private var foods: [SavedFoodUse]
    @Query<SavedFoodsListRequest> private var logged: [SavedFoodUse]
    @Query<MealsListRequest> private var meals: [MealDetail]
    @Query<MealsListRequest> private var recipes: [MealDetail]
    @State private var action: SavedFoodAction?
    let query: String
    @Binding var segment: FoodsSegment

    /// With no query, the listed foods, and a row for Logged foods; a search
    /// covers both.
    init(query: String, segment: Binding<FoodsSegment>) {
        self.query = query
        _segment = segment
        let isSearching = !query.trimmed.isEmpty
        _foods = Query(constant: SavedFoodsListRequest(query: query, scope: isSearching ? .all : .listed))
        _logged = Query(constant: SavedFoodsListRequest(query: "", scope: .logged))
        _meals = Query(constant: MealsListRequest(query: query))
        _recipes = Query(constant: MealsListRequest(query: query, recipes: true))
    }

    var body: some View {
        let isSearching = !query.trimmed.isEmpty
        // While searching, every section with a match shows, under its
        // heading; otherwise only the picked segment, with no heading.
        ThemedList {
            if !isSearching {
                Section {
                    Picker("Show", selection: $segment) {
                        ForEach(FoodsSegment.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if isSearching ? !meals.isEmpty : segment == .meals {
                Section {
                    if meals.isEmpty {
                        Text("No saved meals.").foregroundStyle(.secondary)
                            .boxedRow(isFirst: true, isLast: true)
                    }
                    ForEach(meals) { meal in
                        NavigationLink(value: MealRoute(id: meal.id)) {
                            MealRow(meal: meal)
                        }
                        .boxedRow(isFirst: meal.id == meals.first?.id, isLast: meal.id == meals.last?.id)
                    }
                } header: {
                    header(isSearching ? "Meals" : nil)
                }
            }
            if isSearching ? !recipes.isEmpty : segment == .recipes {
                Section {
                    if recipes.isEmpty {
                        Text("No saved recipes.").foregroundStyle(.secondary)
                            .boxedRow(isFirst: true, isLast: true)
                    }
                    ForEach(recipes) { recipe in
                        NavigationLink(value: MealRoute(id: recipe.id)) {
                            RecipeRow(recipe: recipe)
                        }
                        .boxedRow(isFirst: recipe.id == recipes.first?.id, isLast: recipe.id == recipes.last?.id)
                    }
                } header: {
                    header(isSearching ? "Recipes" : nil)
                }
            }
            if isSearching || segment == .foods {
                Section {
                    if foods.isEmpty {
                        Text(isSearching ? "No saved food matches." : "Foods you create appear here.")
                            .foregroundStyle(.secondary)
                            .boxedRow(isFirst: true, isLast: true)
                    }
                    ForEach(foods) { use in
                        SavedFoodRow(use: use, detail: details(use), action: $action)
                            .boxedRow(isFirst: use.id == foods.first?.id, isLast: use.id == foods.last?.id)
                    }
                } header: {
                    header(isSearching && (!meals.isEmpty || !recipes.isEmpty) ? "Foods" : nil)
                }
            }
            if !isSearching && segment == .foods && !logged.isEmpty {
                Section {
                    NavigationLink(value: LoggedFoodsRoute()) {
                        LabeledContent("Logged foods", value: logged.count.formatted())
                    }
                    .boxedRow(isFirst: true, isLast: true)
                } header: {
                    header(nil)
                }
            }
        }
        .savedFoodActions($action)
    }

    @ViewBuilder private func header(_ title: String?) -> some View {
        if let title {
            BoxedSectionHeader { Text(title).fontWeight(.bold) }
        } else {
            UntitledBoxHeader()
        }
    }

    /// While searching, a food from Logged foods says so first.
    private func details(_ use: SavedFoodUse) -> String {
        let uses = use.useCount == 1 ? "logged once" : "logged \(use.useCount) times"
        let logged: String? = use.food.listed ? nil : "Logged"
        return [logged, use.food.brand, use.food.source.displayName, uses].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The saved foods the Foods tab doesn't list: those saved from a search,
/// scan or restaurant menu, whether logged or added to a meal or recipe,
/// newest use first.
private struct LoggedFoodsList: View {
    @Query<SavedFoodsListRequest> private var foods: [SavedFoodUse]
    @State private var action: SavedFoodAction?

    init() {
        _foods = Query(constant: SavedFoodsListRequest(query: "", scope: .logged))
    }

    var body: some View {
        ThemedList {
            Section {
                if foods.isEmpty {
                    Text("No logged foods.").foregroundStyle(.secondary)
                }
                ForEach(foods) { use in
                    SavedFoodRow(use: use, detail: details(use), action: $action)
                }
            } footer: {
                Text("Foods saved from a search, scan or restaurant menu. Move one to Foods to keep it in your list.")
            }
        }
        .navigationTitle("Logged foods")
        .savedFoodActions($action)
    }

    private func details(_ use: SavedFoodUse) -> String {
        let last = use.lastUsed.map { "last logged \(Format.monthDay($0))" } ?? "never logged"
        return [use.food.brand, use.food.source.displayName, last].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A swipe on a saved food's row.
private enum SavedFoodAction: Identifiable {
    case delete(Food)
    /// Between the Foods tab's list and Logged foods.
    case move(Food)

    var id: String {
        switch self {
        case .delete(let food): "delete-\(food.id ?? 0)"
        case .move(let food): "move-\(food.id ?? 0)"
        }
    }
}

/// A saved food in the Foods tab or in Logged foods: opens the food,
/// and swipes to delete it or to move it to the other list.
private struct SavedFoodRow: View {
    let use: SavedFoodUse
    let detail: String
    @Binding var action: SavedFoodAction?

    var body: some View {
        NavigationLink(value: use.food.id ?? 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(use.food.name)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .swipeActions {
            // Not `role: .destructive`, which hides the row at once even when
            // the food stays: it's in a recipe, or the delete is cancelled.
            Button("Delete") { action = .delete(use.food) }
                .tint(.red)
            Button(use.food.listed ? "Move to Logged" : "Move to Foods") { action = .move(use.food) }
                .tint(.indigo)
        }
    }
}

extension View {
    /// Carries out the swipes of `SavedFoodRow`.
    fileprivate func savedFoodActions(_ action: Binding<SavedFoodAction?>) -> some View {
        modifier(SavedFoodActions(action: action))
    }
}

/// A move happens at once. A delete says which recipes use the food, which
/// then stays, or else asks first.
private struct SavedFoodActions: ViewModifier {
    @Environment(\.appDatabase) private var database
    @Binding var action: SavedFoodAction?
    @State private var pendingDelete: Food?
    /// The number of meals the pending delete removes the food from.
    @State private var pendingDeleteMealCount = 0
    /// Whether deleting it removes it from an everyday list.
    @State private var pendingDeleteIsEveryday = false
    @State private var alert: AlertMessage?

    func body(content: Content) -> some View {
        content
            .onChange(of: action?.id) {
                guard let action else { return }
                self.action = nil
                switch action {
                case .delete(let food): askToDelete(food)
                case .move(let food): move(food)
                }
            }
            .confirmationDialog(
                "Delete “\(pendingDelete?.name ?? "")”? Past entries keep their values."
                    + Format.removedFromMeals(pendingDeleteMealCount, everyday: pendingDeleteIsEveryday),
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let id = pendingDelete?.id {
                        do {
                            try database.deleteFood(id: id)
                        } catch {
                            alert = AlertMessage(error: error)
                        }
                    }
                    pendingDelete = nil
                }
            }
            // Not `alert(item:)` with an `Alert`: inside SavedFoodsView's own
            // `alert(item:)`, that one never shows.
            .alert(
                alert?.title ?? "", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } }),
                presenting: alert
            ) { _ in
                Button("OK") {}
            } message: {
                Text($0.text)
            }
    }

    private func askToDelete(_ food: Food) {
        let recipeNames = food.id.flatMap { try? database.recipeNames(usingFoodID: $0) } ?? []
        guard recipeNames.isEmpty else {
            alert = AlertMessage(error: AppDatabaseError.usedInRecipes(names: recipeNames))
            return
        }
        pendingDeleteMealCount = food.id.flatMap { try? database.mealCount(usingFoodID: $0) } ?? 0
        pendingDeleteIsEveryday = food.id.flatMap { try? database.isInEverydayMeal(foodID: $0) } ?? false
        pendingDelete = food
    }

    private func move(_ food: Food) {
        guard let id = food.id else { return }
        do {
            try database.setFoodListed(id: id, listed: !food.listed)
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

extension FoodSource {
    /// The source's name on a saved food's row. None for `manual`: typed
    /// foods and restaurant items show their brand instead.
    fileprivate var displayName: String? {
        switch self {
        case .manual: nil
        case .cnf: "Canadian Nutrient File"
        case .off: "Open Food Facts"
        }
    }
}

/// Loads a saved food and shows it in the form. A save goes back to the
/// foods list. When the save changed the values and past entries still use
/// the old ones, it first asks whether to update them (CUJ 5). "Log…" logs
/// the food and stays here.
private struct FoodEditScreen: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Query<FoodDetailRequest> private var detail: FoodDetail?
    /// The past entries to offer updating; non-empty shows the dialog.
    @State private var olderIDs: [Int64] = []
    @State private var isChoosingEntries = false
    @State private var isLogging = false
    @State private var shareFile: ShareFile?
    @State private var alert: AlertMessage?

    init(foodID: Int64) {
        _detail = Query(constant: FoodDetailRequest(foodID: foodID))
    }

    var body: some View {
        if let detail {
            FoodFormView(
                model: FoodFormModel(draft: FoodDraft(food: detail.food, portions: detail.portions), foodID: detail.food.id),
                notice: detail.food.listed ? nil : .inLogged,
                onSaved: { saved in afterSave(before: detail.food, saved: saved) },
                onLog: { isLogging = true },
                onShare: { share(detail.food) })
            .shareSheet($shareFile)
            .alert(
                olderIDs.count == 1 ? "Update 1 past entry?" : "Update \(olderIDs.count) past entries?",
                isPresented: isAskingBinding, presenting: olderIDs
            ) { ids in
                Button("Update All") { updateAll(ids) }
                Button("Choose…") { isChoosingEntries = true }
                Button("Not Now", role: .cancel) { dismiss() }
            } message: { _ in
                Text("They still use the old values. Amounts stay the same.")
            }
            .sheet(isPresented: $isChoosingEntries, onDismiss: { dismiss() }) {
                if let id = detail.food.id { OlderEntriesSheet(foodID: id) }
            }
            .sheet(isPresented: $isLogging) {
                if let id = detail.food.id { LogItemSheet(item: .food(id: id), today: appState.today) }
            }
            .alert(item: $alert) { message in
                Alert(title: Text(message.title), message: Text(message.text))
            }
        } else {
            ProgressView()
        }
    }

    private var isAskingBinding: Binding<Bool> {
        Binding(get: { !olderIDs.isEmpty }, set: { if !$0 { olderIDs = [] } })
    }

    /// Goes back, unless the save changed the values and past entries now
    /// differ: then asks first. A rename alone never asks.
    private func afterSave(before: Food, saved: Food) {
        guard let id = saved.id, saved.nutrients != before.nutrients || saved.basis != before.basis else {
            dismiss()
            return
        }
        let ids = (try? database.olderEntryIDs(foodID: id)) ?? []
        if ids.isEmpty {
            dismiss()
        } else {
            olderIDs = ids
        }
    }

    private func share(_ food: Food) {
        guard let id = food.id else { return }
        do {
            shareFile = try ShareFile(database.sharedItem(foodID: id))
        } catch {
            alert = AlertMessage(title: "Couldn't share", error: error)
        }
    }

    private func updateAll(_ ids: [Int64]) {
        do {
            try database.applyCurrentFoodValues(entryIDs: ids)
            dismiss()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
