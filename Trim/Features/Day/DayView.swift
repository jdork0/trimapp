import GRDBQuery
import SwiftUI

/// The Day screen: date header, totals, the meal slots (visible ones, and
/// hidden ones that have entries this day), alcohol and, unless it is off,
/// exercise.
struct DayView: View {
    @Environment(AppState.self) private var appState
    @State private var showDatePicker = false

    var body: some View {
        NavigationStack {
            DayContent(date: appState.selectedDate)
                // Swipe left for the next day, right for the previous.
                .pageSwipe(onPage: move(by:))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { move(by: -1) } label: {
                            Image(systemName: "chevron.left").accessibilityLabel("Previous day")
                        }
                    }
                    ToolbarItem(placement: .principal) {
                        Button { showDatePicker = true } label: {
                            Text(title).font(.headline)
                        }
                        .foregroundStyle(.primary)
                        .accessibilityHint("Choose a day")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { move(by: 1) } label: {
                            Image(systemName: "chevron.right").accessibilityLabel("Next day")
                        }
                    }
                }
        }
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet()
        }
    }

    private var title: String {
        let date = appState.selectedDate
        switch date {
        case appState.today: return "Today"
        case appState.today.adding(days: -1): return "Yesterday"
        case appState.today.adding(days: 1): return "Tomorrow"
        default: return Format.shortDay(date)
        }
    }

    private func move(by days: Int) {
        appState.selectedDate = appState.selectedDate.adding(days: days)
    }
}

/// A graphical calendar for jumping to a day, with a Today button.
private struct DatePickerSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker("Day", selection: selection, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle("Choose a day")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Today") {
                            appState.selectedDate = appState.today
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    private var selection: Binding<Date> {
        Binding(
            get: { appState.selectedDate.noonDate },
            set: { appState.selectedDate = LocalDate(containing: $0) })
    }
}

/// The day's content. A new date updates the request.
private struct DayContent: View {
    /// The sheets the Day screen opens.
    enum Sheet: Identifiable {
        case add(Slot)
        case editFood(entryID: Int64)
        case editQuick(entryID: Int64, kcal: Double, slot: Slot)
        case copy(Slot)
        case exercise(ExerciseEntry?)
        /// A drink to edit, or a new one starting in the slot (nil: none).
        case drink(DrinkEntry?, slot: Slot?)
        /// The day's nutrients, or one slot's.
        case nutrients(Slot?)

        var id: String {
            switch self {
            case .add(let slot): "add-\(slot.rawValue)"
            case .editFood(let id): "food-\(id)"
            case .editQuick(let id, _, _): "quick-\(id)"
            case .copy(let slot): "copy-\(slot.rawValue)"
            case .exercise(let entry): "exercise-\(entry?.id.map(String.init) ?? "new")"
            case .drink(let entry, let slot):
                "drink-\(entry?.id.map(String.init) ?? "new-\(slot?.rawValue ?? "none")")"
            case .nutrients(let slot): "nutrients-\(slot.map { "\($0.rawValue)" } ?? "day")"
            }
        }
    }

    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @Environment(\.healthSync) private var health
    @Query<DayRequest> private var day: DayData
    @State private var sheet: Sheet?
    @State private var alert: AlertMessage?
    /// The slot being saved as a meal; non-nil shows the name prompt.
    @State private var savingSlot: Slot?
    @State private var mealName = ""
    /// Shown after "Save as meal" skipped some entries.
    @State private var skippedNotice: String?
    /// The slot whose everyday foods are about to be replaced; non-nil asks.
    @State private var replacingEveryday: Slot?
    /// Shown after "Save as everyday meal".
    @State private var everydayNotice: String?

    let date: LocalDate

    init(date: LocalDate) {
        self.date = date
        _day = Query(constant: DayRequest(date: date))
    }

    var body: some View {
        ThemedList {
            if SigningExpiry.shouldWarn(expiry: appState.signingExpiry, now: .now), let expiry = appState.signingExpiry {
                Section {
                    Label(
                        "Trim stops opening on \(expiry.formatted(date: .abbreviated, time: .omitted)). Export, then install a new build.",
                        systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                }
            }

            Section {
                // A tap gesture rather than a Button: in a List a Button
                // still fires after a drag, so a day swipe would open Week.
                DaySummary(day: day)
                    .contentShape(.rect)
                    .onTapGesture { appState.selectedTab = .week }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Shows the week")
                    .accessibilityAction { appState.selectedTab = .week }
                // Its own row: inside `DaySummary` the tap gesture and the
                // combined accessibility element would swallow it.
                if day.settings.nutrientsEnabled {
                    Button {
                        sheet = .nutrients(nil)
                    } label: {
                        Label("Nutrients", systemImage: "list.bullet.rectangle")
                    }
                }
            }

            ForEach(day.daySlots) { mealSlot in
                let slot = mealSlot.slot
                SlotSection(
                    title: mealSlot.name,
                    isHidden: mealSlot.hidden,
                    entries: day.entries(in: slot),
                    drinks: day.drinks(in: slot),
                    moveTargets: day.slots.visible.filter { $0.slot != slot },
                    onAdd: { sheet = .add(slot) },
                    onEdit: edit,
                    onDelete: { entry in perform { try database.deleteEntry(id: entry.id!) } },
                    onMove: { entry, target in perform { try database.moveEntry(id: entry.id!, to: target) } },
                    onCopy: { sheet = .copy(slot) },
                    onNutrients: day.settings.nutrientsEnabled ? { sheet = .nutrients(slot) } : nil,
                    onSaveAsMeal: {
                        mealName = mealSlot.name
                        savingSlot = slot
                    },
                    onSaveAsEveryday: mealSlot.hidden ? nil : { askToSaveAsEveryday(slot) },
                    onEditDrink: { sheet = .drink($0, slot: nil) },
                    onDeleteDrink: { drink in perform { try database.deleteDrink(id: drink.id!) } },
                    onAddDrink: day.settings.alcoholEnabled && !mealSlot.hidden
                        ? { sheet = .drink(nil, slot: slot) } : nil)
            }

            // Shown on a day with drinks even when the setting is off: it
            // lists the drinks with no slot, so the totals match what is
            // listed. Its header repeats the day's standard drinks, slots
            // included, from the summary at the top. With every drink in a
            // slot it shows the day's standard drinks, if any, and no rows.
            if day.settings.alcoholEnabled || !day.drinks.isEmpty {
                AlcoholSection(
                    drinks: day.drinksWithoutSlot,
                    dayStandardDrinks: day.totals.standardDrinks,
                    onAdd: { sheet = .drink(nil, slot: nil) },
                    onEdit: { sheet = .drink($0, slot: nil) },
                    onDelete: { drink in perform { try database.deleteDrink(id: drink.id!) } })
            }

            if day.settings.exerciseMode != .off {
                ExerciseSection(
                    entries: day.exercise,
                    steps: day.steps,
                    stepKcal: day.totals.stepKcal,
                    stepBaseline: day.settings.stepBaseline,
                    stepGoal: day.settings.stepGoal,
                    uncounted: day.uncountedWorkouts,
                    deleted: day.deletedWorkouts,
                    mode: day.settings.exerciseMode,
                    loggedKcal: day.totals.exerciseKcal,
                    summaryKcal: day.summaryExercise,
                    onAdd: { sheet = .exercise(nil) },
                    onEdit: { sheet = .exercise($0) },
                    onDelete: { entry in perform { try database.deleteExercise(id: entry.id!) } },
                    onCount: { entry in perform { try database.countWorkout(id: entry.id!) } },
                    onRestore: restore)
            }
        }
        .sheet(item: $sheet, content: sheetContent)
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        .alert(
            "Save \(savingSlot.map(day.slots.name(of:)) ?? "") as a meal",
            isPresented: Binding(get: { savingSlot != nil }, set: { if !$0 { savingSlot = nil } }),
            presenting: savingSlot
        ) { slot in
            TextField("Name", text: $mealName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { saveAsMeal(slot) }
        } message: { _ in
            Text("Find it under Meals when you add food, and edit it in the Foods tab.")
        }
        .alert(
            "Meal saved",
            isPresented: Binding(get: { skippedNotice != nil }, set: { if !$0 { skippedNotice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(skippedNotice ?? "")
        }
        .alert(
            "Replace \(replacingEveryday.map(day.slots.name(of:)) ?? "")'s everyday foods?",
            isPresented: Binding(get: { replacingEveryday != nil }, set: { if !$0 { replacingEveryday = nil } }),
            presenting: replacingEveryday
        ) { slot in
            Button("Cancel", role: .cancel) {}
            Button("Replace") { saveAsEveryday(slot) }
        } message: { _ in
            Text("The foods here take the place of the ones added every day now. Days already logged don't change.")
        }
        .alert(
            "Everyday meal saved",
            isPresented: Binding(get: { everydayNotice != nil }, set: { if !$0 { everydayNotice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(everydayNotice ?? "")
        }
    }

    /// Asks first when the slot already has everyday foods.
    private func askToSaveAsEveryday(_ slot: Slot) {
        perform {
            if try database.hasEverydayMeal(slot: slot) {
                replacingEveryday = slot
            } else {
                saveAsEveryday(slot)
            }
        }
    }

    private func saveAsEveryday(_ slot: Slot) {
        perform {
            let skipped = try database.saveSlotAsEveryday(date: date, slot: slot, today: appState.today)
            let saved = "Added to \(day.slots.name(of: slot)) every day from tomorrow. Change it in Settings → Everyday meals."
            everydayNotice = skipped > 0 ? "\(saved)\n\n\(Self.skippedText(skipped))" : saved
        }
    }

    private static func skippedText(_ count: Int) -> String {
        "\(count == 1 ? "1 item" : "\(count) items") skipped (quick adds, drinks, deleted foods, recipes with no ingredients, or amounts the food no longer has)."
    }

    private func saveAsMeal(_ slot: Slot) {
        perform {
            let skipped = try database.saveSlotAsMeal(name: mealName, date: date, slot: slot).skipped
            if skipped > 0 {
                skippedNotice = Self.skippedText(skipped)
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .add(let slot):
            AddFoodSheet(destination: .log(date, slot), onDone: close)
        case .editFood(let entryID):
            NavigationStack {
                AmountSheet(mode: .edit(entryID: entryID), onDone: close)
            }
        case .editQuick(let entryID, let kcal, let slot):
            QuickAddSheet(mode: .edit(entryID: entryID, kcal: kcal, slot: slot), onSaved: close)
        case .copy(let slot):
            CopySlotSheet(targetDate: date, targetSlot: slot)
        case .exercise(let entry):
            ExerciseFormSheet(date: date, entry: entry)
        case .drink(let entry, let slot):
            DrinkFormSheet(date: date, entry: entry, slot: slot)
        case .nutrients(let slot?):
            NutrientsView(
                title: day.slots.name(of: slot),
                totals: NutrientTotals.compute(entries: day.entries(in: slot), drinks: day.drinks(in: slot)),
                settings: day.settings)
        case .nutrients(nil):
            NutrientsView(
                title: Format.shortDay(date),
                totals: NutrientTotals.compute(
                    entries: day.daySlots.flatMap { day.entries(in: $0.slot) }, drinks: day.drinks),
                settings: day.settings,
                targets: day.settings.nutrientTargets(inYear: date.year))
        }
    }

    private func edit(_ entry: LogEntry) {
        guard let id = entry.id else { return }
        sheet = entry.kind == .quick
            ? .editQuick(entryID: id, kcal: entry.kcal, slot: entry.slot) : .editFood(entryID: id)
    }

    private func restore(_ workout: DeletedWorkout) {
        Task {
            do {
                try await health.restore(workout)
            } catch {
                alert = AlertMessage(title: "Couldn't restore", error: error)
            }
        }
    }

    private func close() {
        sheet = nil
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

/// Goal, food, exercise (unless it is off; only what adds to the budget) and
/// remaining (with a minus sign when over the goal), then the macro totals and, on a day with drinks, the
/// day's standard drinks.
private struct DaySummary: View {
    @Environment(\.lineArt) private var lineArt
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage(AppTheme.showPlateKey) private var showPlate = true
    let day: DayData

    /// Not at the largest text sizes, which don't fit on the plate.
    private var showsPlate: Bool { lineArt && showPlate && !textSize.isAccessibilitySize }

    var body: some View {
        let figures = AnyLayout.row(at: textSize, alignment: .top)
        VStack(alignment: .leading, spacing: 10) {
            if showsPlate {
                plate
            }
            figures {
                if let goal = day.goal {
                    figure("Goal", Format.kcal(goal))
                }
                figure("Food", Format.kcal(day.totals.foodKcal))
                if day.settings.exerciseMode != .off {
                    figure("Exercise", Format.kcal(day.summaryExercise))
                }
                // With the plate shown, it's there instead.
                if !showsPlate, let remaining = day.remaining {
                    figure("Remaining", Format.remainingKcal(remaining))
                }
            }
            // Hidden while a goal is set now: on a past day from when the goal
            // was cleared, setting one wouldn't fill it in. With no goal now
            // it shows even on such a day, as general advice.
            if day.goal == nil, day.settings.goalKcal == nil {
                Text("Set a daily goal in Settings to see what's remaining.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let targets = day.macroTargets {
                figures {
                    macro("Protein", day.totals.protein, of: targets.protein)
                    macro("Fat", day.totals.fat, of: targets.fat)
                    macro("Carbs", day.totals.carbs, of: targets.carbs)
                }
            } else {
                HStack(spacing: 16) {
                    macro("Protein", day.totals.protein)
                    macro("Fat", day.totals.fat)
                    macro("Carbs", day.totals.carbs)
                }
                .font(.subheadline)
            }
            // Every drink of the day, in a slot or not. Only on a day with
            // drinks.
            if day.totals.standardDrinks > 0 {
                Text(Format.standardDrinks(day.totals.standardDrinks))
                    .font(.subheadline)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 4)
    }

    /// The app icon's place setting, with what remains on the plate, or the
    /// food logged on a day with no goal.
    private var plate: some View {
        PlateGauge(progress: day.budgetProgress) {
            VStack(spacing: 0) {
                Text(day.remaining.map { Format.remainingKcal($0) } ?? Format.kcal(day.totals.foodKcal))
                    .font(.system(size: 28, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(day.remaining == nil ? "kcal" : "remaining")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 168)
        .padding(.bottom, 8)
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func macro(_ title: String, _ total: Double) -> some View {
        Text("\(title) \(Format.whole(total)) g")
    }

    private func macro(_ title: String, _ total: Double, of target: Double) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("\(Format.whole(total)) / \(Format.whole(target)) g")
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(Format.whole(total)) of \(Format.whole(target)) grams")
    }
}
