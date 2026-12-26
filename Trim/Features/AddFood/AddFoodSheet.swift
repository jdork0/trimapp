import GRDBQuery
import SwiftUI

/// Search saved foods, CNF, restaurants and Open Food Facts, scan, create a
/// food, or quick add, for one
/// date and slot; or, in the meal editor, pick a food to add to a meal or a
/// recipe.
struct AddFoodSheet: View {
    /// Where a chosen food goes.
    enum Destination: Hashable {
        /// Logged on this day, in this slot.
        case log(LocalDate, Slot)
        /// Added to this saved meal or recipe as an item.
        case meal(id: Int64, name: String, isRecipe: Bool)

        func title(slots: MealSlots) -> String {
            switch self {
            case .log(_, let slot): slots.name(of: slot)
            case .meal(_, let name, _): name
            }
        }
    }

    /// The list shown before a search.
    enum Segment: Hashable {
        case recent, foods, meals, recipes

        var title: String {
            switch self {
            case .recent: "Recent"
            case .foods: "Foods"
            case .meals: "Meals"
            case .recipes: "Recipes"
            }
        }

        /// The segments for a destination. A meal can't hold another meal,
        /// and a recipe can't hold a meal or another recipe.
        static func offered(for destination: Destination) -> [Segment] {
            switch destination {
            case .log: [.recent, .foods, .meals, .recipes]
            case .meal(_, _, let isRecipe): isRecipe ? [.recent, .foods] : [.recent, .foods, .recipes]
            }
        }
    }

    enum Route: Hashable {
        case savedFood(Int64)
        case cnfFood(CNFFood)
        /// The manual form. A scan that found nothing passes its barcode,
        /// any name and brand Open Food Facts had, and the notice to show.
        case newFood(name: String, brand: String? = nil, barcode: String? = nil, notice: String? = nil)
        case scan
        /// The check of a food that isn't saved yet: an Open Food Facts
        /// product or a restaurant item.
        case scannedFood(FoodDraft)
        /// The preview of a saved meal, to log it.
        case meal(Int64)
    }

    @Environment(\.dismiss) private var dismiss
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var path: [Route] = []
    @State private var query = ""
    @State private var showQuickAdd = false
    @State private var showStoreLabel = false
    /// Whether Recent lists only this meal's foods. Remembered between uses.
    @AppStorage("recentThisMealOnly") private var thisMealOnly = true

    let destination: Destination
    /// Closes the whole sheet after something is logged or added.
    let onDone: () -> Void

    /// The slot when logging; nil when adding to a meal.
    private var slot: Slot? {
        if case .log(_, let slot) = destination { slot } else { nil }
    }

    var body: some View {
        NavigationStack(path: $path) {
            AddFoodResults(
                query: query,
                slot: slot,
                segments: Segment.offered(for: destination),
                thisMealOnly: $thisMealOnly,
                onScan: { path.append(.scan) },
                onQuickAdd: { showQuickAdd = true },
                onCreate: { path.append(.newFood(name: query.trimmed)) })
                .searchable(
                    text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search foods")
                .autocorrectionDisabled()
                .navigationTitle("Add to \(destination.title(slots: slots))")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    // Two lines, so the meal fits on narrow phones.
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text("Add to \(destination.title(slots: slots))").font(.headline).lineLimit(1)
                            if case .log(let date, _) = destination {
                                Text(Format.shortDay(date)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .navigationDestination(for: Route.self, destination: destination)
        }
        .sheet(isPresented: $showQuickAdd) {
            if case .log(let date, let slot) = destination {
                QuickAddSheet(mode: .add(date: date, slot: slot), onSaved: onDone)
            }
        }
        .alert("Store label — search or enter manually", isPresented: $showStoreLabel) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Barcodes printed in the store carry a price or weight, not a product.")
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .savedFood(let foodID):
            AmountSheet(mode: .logSaved(foodID: foodID, destination: destination), onDone: onDone)
        case .cnfFood(let food):
            AmountSheet(
                mode: .logNewCNF(food, destination: destination), onDone: onDone,
                onOpenSaved: { path = [.savedFood($0)] })
        case .meal(let mealID):
            if case .log(let date, let slot) = destination {
                LogMealView(mealID: mealID, date: date, slot: slot, onDone: onDone)
            }
        case .newFood(let name, let brand, let barcode, let notice):
            FoodFormView(
                model: FoodFormModel(name: name, brand: brand, barcode: barcode), saveTitle: "Next",
                notice: notice.map(FormNotice.search), onSaved: openAmount,
                onOpenSaved: { path = [.savedFood($0)] })
        case .scannedFood(let draft):
            FoodFormView(
                model: FoodFormModel(draft: draft), saveTitle: "Next", notice: .checkFirstUse,
                onSaved: openAmount, onOpenSaved: { path = [.savedFood($0)] })
        case .scan:
            ScannerView(
                onOutcome: show,
                onEnterManually: { path = [.newFood(name: "", barcode: $0)] })
        }
    }

    /// Replaces the form, so Back doesn't return to a saved form.
    private func openAmount(_ food: Food) {
        if let id = food.id { path = [.savedFood(id)] }
    }

    /// Replaces the scanner with the screen for the outcome.
    private func show(_ outcome: ScanOutcome) {
        switch outcome {
        case .saved(let food):
            if let id = food.id { path = [.savedFood(id)] }
        case .newProduct(let draft):
            path = [.scannedFood(draft)]
        case .notFound(let barcode, let name, let brand):
            path = [.newFood(name: name ?? "", brand: brand, barcode: barcode, notice: "Not found on Open Food Facts")]
        case .networkError(let barcode):
            path = [.newFood(name: "", barcode: barcode)]
        case .inStore:
            path = []
            showStoreLabel = true
        case .invalid:
            break
        }
    }
}

/// The result list for one query. A new query updates the saved-food
/// request; CNF, restaurant and offline Open Food Facts results load after
/// a 250 ms pause in typing. Before a query, scan and quick add come first,
/// then a picker and the list it picks: the recent foods, the Foods tab's
/// listed foods, the meals or the recipes. A search covers all of them.
///
/// With no slot (adding to a meal), there is no quick add, no Meals list
/// and no Recent slot filter. Adding to a recipe also leaves out recipes.
private struct AddFoodResults: View {
    @Environment(\.cnfDatabase) private var cnf
    @Query<SavedFoodSearchRequest> private var saved: SavedFoodSearch
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @Query<MealsListRequest> private var meals: [MealDetail]
    @Query<MealsListRequest> private var recipes: [MealDetail]
    @Query(SavedFoodsListRequest(query: "", scope: .listed)) private var listedFoods: [SavedFoodUse]
    @State private var segment = AddFoodSheet.Segment.recent
    @State private var cnfResults: [CNFFood] = []
    @Environment(\.restaurantDatabase) private var restaurants
    @Environment(\.appDatabase) private var database
    @State private var restaurantHits: [RestaurantHit] = []
    @Environment(\.scanLookup) private var scanLookup
    /// Matches in the bundled copy of Open Food Facts.
    @State private var offlineHits: [OFFSearchHit] = []
    /// The live Open Food Facts search, run only on a tap: the API allows
    /// about 10 searches a minute.
    @State private var offSearch: OFFSearchState = .idle
    @Binding var thisMealOnly: Bool

    private enum OFFSearchState {
        case idle, loading
        case found([OFFSearchHit])
        case failed(String)
    }

    let query: String
    let slot: Slot?
    let segments: [AddFoodSheet.Segment]
    let onScan: () -> Void
    let onQuickAdd: () -> Void
    let onCreate: () -> Void

    init(
        query: String, slot: Slot?, segments: [AddFoodSheet.Segment], thisMealOnly: Binding<Bool>,
        onScan: @escaping () -> Void, onQuickAdd: @escaping () -> Void, onCreate: @escaping () -> Void
    ) {
        self.query = query
        self.slot = slot
        self.segments = segments
        _thisMealOnly = thisMealOnly
        self.onScan = onScan
        self.onQuickAdd = onQuickAdd
        self.onCreate = onCreate
        // Without a slot the filter is ignored, and the stored choice kept.
        _saved = Query(constant: SavedFoodSearchRequest(
            query: query, slot: thisMealOnly.wrappedValue ? slot : nil,
            includesRecipes: segments.contains(.recipes)))
        _meals = Query(constant: MealsListRequest(query: query))
        _recipes = Query(constant: MealsListRequest(query: query, recipes: true))
    }

    /// Meals with items, for the Meals lists; none when adding to a meal.
    private var listedMeals: [MealDetail] {
        segments.contains(.meals) ? meals.filter { !$0.items.isEmpty } : []
    }

    /// Recipes with ingredients; none when adding to a recipe.
    private var listedRecipes: [MealDetail] {
        segments.contains(.recipes) ? recipes.filter { !$0.items.isEmpty } : []
    }

    var body: some View {
        ThemedList {
            if query.trimmed.isEmpty {
                Section {
                    Button(action: onScan) {
                        Label("Scan a barcode", systemImage: "barcode.viewfinder").lineArtAction()
                    }
                    if slot != nil {
                        Button(action: onQuickAdd) {
                            Label("Quick add calories", systemImage: "plus.circle").lineArtAction()
                        }
                    }
                }
                Section {
                    Picker("Show", selection: $segment) {
                        ForEach(segments, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                segmentSection
            } else {
                if !listedMeals.isEmpty {
                    Section("Meals") { mealRows }
                }
                if !listedRecipes.isEmpty {
                    Section("Recipes") { recipeRows }
                }
                let groups = FoodRanking.merge(saved: saved.foods, cnf: cnfResults, savedByCNFID: saved.savedByCNFID)
                if !groups.saved.isEmpty {
                    Section("My foods") {
                        ForEach(groups.saved) { savedFoodRow($0.food) }
                    }
                }
                if cnf != nil, !groups.cnf.isEmpty {
                    Section("Canadian Nutrient File") {
                        ForEach(groups.cnf) { food in
                            NavigationLink(value: AddFoodSheet.Route.cnfFood(food)) {
                                FoodRow(name: food.name, brand: nil, detail: "\(Format.kcal(food.per100g.kcal)) kcal / 100 g")
                            }
                        }
                    }
                }
                restaurantSection(savedIDs: Set(saved.foods.compactMap(\.food.id)))
            }
            if !query.trimmed.isEmpty {
                offSection(savedIDs: Set(saved.foods.compactMap(\.food.id)))
            }
            // Not under Meals or Recipes, where a new food wouldn't appear.
            if !query.trimmed.isEmpty || segment == .recent || segment == .foods {
                Section {
                    Button(query.trimmed.isEmpty ? "Create a food manually" : "Create “\(query.trimmed)” manually", action: onCreate).lineArtAction()
                }
            }
        }
        .task(id: query) { await searchLocal() }
        // Not in the task above: that also runs when Back returns here, and
        // would throw away the results.
        .onChange(of: query) { offSearch = .idle }
    }

    /// The picked list, before a search.
    @ViewBuilder
    private var segmentSection: some View {
        switch segment {
        case .recent:
            Section {
                if saved.foods.isEmpty {
                    emptyText(slot.flatMap { thisMealOnly ? "Foods you log for \(slots.name(of: $0)) appear here." : nil }
                              ?? "Foods you log appear here.")
                }
                ForEach(saved.foods) { savedFoodRow($0.food) }
            } header: {
                if let slot {
                    HStack {
                        Text("Recent")
                        Spacer()
                        Picker("Recent foods from", selection: $thisMealOnly) {
                            Text(slots.name(of: slot)).tag(true)
                            Text("All meals").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                        .textCase(nil)
                    }
                }
            }
        case .foods:
            Section {
                if listedFoods.isEmpty { emptyText("Foods you create appear here.") }
                ForEach(listedFoods) { savedFoodRow($0.food) }
            }
        case .meals:
            Section {
                if listedMeals.isEmpty { emptyText("Meals with foods appear here.") }
                mealRows
            }
        case .recipes:
            Section {
                if listedRecipes.isEmpty { emptyText("Recipes with ingredients appear here.") }
                recipeRows
            }
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary)
    }

    /// Offline matches, then the live search. A saved food already under My
    /// foods isn't repeated, and live results leave out products already
    /// shown from the offline copy.
    private func offSection(savedIDs: Set<Int64>) -> some View {
        Section {
            ForEach(offlineHits.filter { !Self.isListed($0, savedIDs: savedIDs) }) { offRow($0) }
            switch offSearch {
            case .idle:
                Button {
                    Task { await searchOFF() }
                } label: {
                    Label(
                        offlineHits.isEmpty ? "Search Open Food Facts online for “\(query.trimmed)”" : "Search online for more",
                        systemImage: "globe")
                }
            case .loading:
                HStack {
                    Text("Searching Open Food Facts…").foregroundStyle(.secondary)
                    Spacer()
                    ProgressView()
                }
            case .found(let hits):
                let shown = Set(offlineHits.map(\.id))
                let more = hits.filter { !shown.contains($0.id) && !Self.isListed($0, savedIDs: savedIDs) }
                if more.isEmpty {
                    Text(offlineHits.isEmpty
                         ? "No products sold in Canada match “\(query.trimmed)”."
                         : "No more products found online.")
                        .foregroundStyle(.secondary)
                }
                ForEach(more) { offRow($0) }
            case .failed(let message):
                Text(message).foregroundStyle(.red)
                Button("Try again") {
                    Task { await searchOFF() }
                }
            }
        } header: {
            Text("Open Food Facts")
        } footer: {
            if case .idle = offSearch {
                Text("Products sold in Canada. Searching online sends what you typed to Open Food Facts.")
            }
        }
    }

    /// Restaurant items. One already saved opens as saved, and isn't
    /// repeated when My foods lists it.
    @ViewBuilder
    private func restaurantSection(savedIDs: Set<Int64>) -> some View {
        let hits = restaurantHits.filter { hit in hit.saved?.id.map { !savedIDs.contains($0) } ?? true }
        if !hits.isEmpty {
            Section("Restaurants") {
                ForEach(hits) { hit in
                    if let food = hit.saved {
                        savedFoodRow(food)
                    } else {
                        NavigationLink(value: AddFoodSheet.Route.scannedFood(RestaurantMapper.draft(hit.item))) {
                            FoodRow(
                                name: hit.item.name, brand: hit.item.restaurant,
                                detail: "\(Format.kcal(hit.item.kcal)) kcal / \(hit.item.servingLabel)")
                        }
                    }
                }
            }
        }
    }

    /// Saved meals with items. One that can't be logged is still listed,
    /// marked, so its preview can say which item needs fixing.
    private var mealRows: some View {
        ForEach(listedMeals) { meal in
            NavigationLink(value: AddFoodSheet.Route.meal(meal.id)) {
                MealRow(meal: meal)
            }
        }
    }

    /// A recipe opens the amount screen for its linked food, so it is logged
    /// by the serving, as one entry.
    private var recipeRows: some View {
        ForEach(listedRecipes) { recipe in
            NavigationLink(value: AddFoodSheet.Route.savedFood(recipe.meal.recipeFoodId ?? 0)) {
                RecipeRow(recipe: recipe)
            }
        }
    }

    /// A saved food that My foods already lists.
    private static func isListed(_ hit: OFFSearchHit, savedIDs: Set<Int64>) -> Bool {
        if case .saved(let food) = hit, let id = food.id { savedIDs.contains(id) } else { false }
    }

    @ViewBuilder
    private func offRow(_ hit: OFFSearchHit) -> some View {
        switch hit {
        case .saved(let food):
            savedFoodRow(food)
        case .new(let draft):
            NavigationLink(value: AddFoodSheet.Route.scannedFood(draft)) {
                FoodRow(
                    name: draft.name, brand: draft.brand,
                    detail: "\(Format.kcal(draft.per100OrServing.kcal)) kcal / \(Format.basisText(basis: draft.basis, servingLabel: draft.servingLabel))")
            }
        }
    }

    private func searchOFF() async {
        let text = query.trimmed
        offSearch = .loading
        let outcome = await scanLookup.search(text: text)
        // Typing since the tap has already reset the section.
        guard query.trimmed == text else { return }
        switch outcome {
        case .found(let hits):
            offSearch = .found(hits)
        case .busy:
            offSearch = .failed("Open Food Facts is busy, or allows only a few searches a minute. Try again in a minute.")
        case .networkError:
            offSearch = .failed("Network error — couldn't reach Open Food Facts.")
        }
    }

    private func savedFoodRow(_ food: Food) -> some View {
        NavigationLink(value: AddFoodSheet.Route.savedFood(food.id ?? 0)) {
            FoodRow(
                name: food.name, brand: food.brand,
                detail: "\(Format.kcal(food.kcal)) kcal / \(Format.basisText(basis: food.basis, servingLabel: food.servingLabel))")
        }
    }

    /// The bundled CNF, restaurant and Open Food Facts searches, after a
    /// pause in typing.
    private func searchLocal() async {
        let text = query.trimmed
        guard !text.isEmpty else {
            cnfResults = []
            restaurantHits = []
            offlineHits = []
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let cnf = cnf
        let restaurants = restaurants
        async let cnfFound: [CNFFood]? = if let cnf { try? await cnf.search(text) } else { nil }
        async let restaurantsFound: [RestaurantItem] =
            if let restaurants { (try? await restaurants.search(text)) ?? [] } else { [] }
        async let offFound = scanLookup.searchOffline(text: text)
        let (cnfResults, restaurantItems, offlineHits) = await (cnfFound, restaurantsFound, offFound)
        guard !Task.isCancelled else { return }
        if let cnfResults {
            self.cnfResults = cnfResults
        }
        restaurantHits = RestaurantDatabase.hits(restaurantItems, database: database)
        self.offlineHits = offlineHits
    }
}

private struct FoodRow: View {
    let name: String
    let brand: String?
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            Text([brand, detail].compactMap { $0 }.joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
