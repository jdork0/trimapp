import GRDBQuery
import SwiftUI

/// Settings → Goal weight: the goal, what the suggested calories are worked out
/// from, and the suggestion. Only its button changes the daily goal.
struct WeightGoalView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @Environment(\.dynamicTypeSize) private var textSize
    @Query(WeightRequest()) private var data: WeightData

    /// Shown by Settings, because this page has closed by the time a number
    /// left in a field turns out to be refused.
    @Binding var unsaved: AlertMessage?

    private enum Field: CaseIterable, Hashable {
        case goal, birthYear, height
    }

    @State private var texts: [Field: String] = [:]
    @State private var messages: [Field: String] = [:]
    @FocusState private var focused: Field?
    @State private var alert: AlertMessage?

    private var settings: AppSettings { data.settings }
    private var latest: WeightPoint? { data.summary.weight.latest }

    private var result: Result<CalorieSuggestion, CalorieSuggestion.Unavailable> {
        CalorieSuggestion.compute(
            settings: settings, weight: latest, bodyFat: data.summary.bodyFat.latest, year: appState.today.year)
    }

    /// Losing until there is a goal and a reading to compare.
    private var direction: WeightDirection {
        guard let latest, let goal = settings.goalWeight else { return .lose }
        return WeightDirection(from: latest.value, to: goal)
    }

    var body: some View {
        ThemedForm {
            if settings.weightEnabled {
                goalSection
                aboutYouSection
                activitySection
                formulaSection
                suggestionSection
            } else {
                Section {
                    Text("Turn on Track weight in Settings > Weight to set a goal weight.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Goal weight")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Not in `.keyboard`, as in `SettingsView`.
            if focused != nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { focused = nil }
                }
            }
        }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        .onAppear {
            messages = [:]
            for field in Field.allCases { texts[field] = stored(field) }
        }
        .onChange(of: settings) {
            for field in Field.allCases where field != focused && messages[field] == nil {
                texts[field] = stored(field)
            }
        }
        .onChange(of: focused) { old, _ in
            // Moving straight to another field also saves the one left.
            if let old { save(old) }
        }
        .onDisappear(perform: saveOnLeaving)
    }

    // MARK: Sections

    private var goalSection: some View {
        Section {
            numberRow("Goal weight", field: .goal, prompt: "None", unit: "kg")
            Picker("Pace", selection: binding(direction.usable(settings.weightPace), set: database.setWeightPace)) {
                ForEach(direction.paces, id: \.self) { pace in
                    Text(pace == .maintain ? "Maintain weight" : "\(Format.editable(pace.kgPerWeek)) kg/week").tag(pace)
                }
            }
        } footer: {
            message(.goal)
        }
    }

    private var aboutYouSection: some View {
        Section {
            Picker("Sex", selection: binding(settings.sex, set: database.setSex)) {
                Text("Not set").tag(Sex?.none)
                ForEach(Sex.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            numberRow("Birth year", field: .birthYear, prompt: "Not set", unit: nil)
            numberRow("Height", field: .height, prompt: "Not set", unit: "cm")
        } header: {
            Text("About you")
        } footer: {
            // An empty stack would still leave a gap.
            if messages[.birthYear] != nil || messages[.height] != nil {
                VStack(alignment: .leading, spacing: 6) {
                    message(.birthYear)
                    message(.height)
                }
            }
        }
    }

    private var activitySection: some View {
        Section {
            Picker("Activity", selection: binding(settings.activityLevel, set: database.setActivityLevel)) {
                ForEach(ActivityLevel.allCases, id: \.self) { level in
                    VStack(alignment: .leading) {
                        Text(level.title)
                        Text(level.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(Optional(level))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Activity")
                if settings.exerciseMode == .addsToBudget {
                    Text(settings.showsSteps
                        ? "Leave out workouts and extra walking you track in Trim."
                        : "Leave out workouts you track in Trim.")
                        .font(.footnote)
                        .textCase(nil)
                }
            }
        }
    }

    private var formulaSection: some View {
        Section {
            Picker("Formula", selection: usesCunningham) {
                formulaRow("Mifflin-St Jeor", detail: "Uses your weight, height, age and sex. A good choice for most people.")
                    .tag(false)
                formulaRow(
                    "Cunningham (Katch-McArdle)",
                    detail: "Uses your weight and body fat. Only as good as your body fat reading.")
                    .foregroundStyle(settings.bodyFatEnabled ? .primary : .secondary)
                    .tag(true)
                    .selectionDisabled(!settings.bodyFatEnabled)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Formula")
        } footer: {
            if !settings.bodyFatEnabled {
                Text("Turn on Show body fat in Settings > Weight to use Cunningham.")
            }
        }
    }

    private func formulaRow(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Saves only a change from the choice shown. While body fat is hidden, a
    /// tap on Mifflin-St Jeor would otherwise erase a stored Cunningham.
    private var usesCunningham: Binding<Bool> {
        let shown = settings.usesCunningham
        return binding(shown) { new in
            if new != shown { try database.setSuggestWithBodyFat(new) }
        }
    }

    private var suggestionSection: some View {
        Section {
            switch result {
            case .success(let suggestion):
                LabeledContent("Suggested") {
                    Text("\(Format.kcal(suggestion.kcal)) kcal").font(.headline).foregroundStyle(.primary)
                }
                LabeledContent("To stay the same weight", value: "\(Format.kcal(suggestion.maintenanceKcal)) kcal")
                LabeledContent("At rest", value: "\(Format.kcal(suggestion.restingKcal)) kcal")
                if let latest {
                    LabeledContent(
                        "Weight used",
                        value: "\(Format.weight(latest.value)), \(Format.monthDay(latest.date, today: appState.today))")
                }
                Button("Use as daily goal") { perform { try database.setGoal(suggestion.kcal) } }
                    // A number still being typed, or refused, isn't in the suggestion.
                    .disabled(focused != nil || !messages.isEmpty || settings.goalKcal == suggestion.kcal)
            case .failure(let reason):
                Text(reason.text).foregroundStyle(.secondary)
            }
        } header: {
            Text("Suggested calories")
        } footer: {
            if case .success(let suggestion) = result {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(notes(suggestion), id: \.self) { Text($0) }
                }
            }
        }
    }

    /// Only what makes the number limited or less reliable. General advice is
    /// in About.
    private func notes(_ suggestion: CalorieSuggestion) -> [String] {
        var notes: [String] = []
        if suggestion.isMinimum {
            notes.append("This is the lowest Trim suggests, so expect a slower pace.")
        }
        if suggestion.bodyFatMissing {
            notes.append("Using Mifflin-St Jeor: no body fat reading within 30 days of this weight.")
        }
        if let latest, latest.date.days(to: appState.today) > 30 {
            notes.append("Your latest weight is more than 30 days old.")
        }
        return notes
    }

    // MARK: Number fields

    private func numberRow(_ title: String, field: Field, prompt: String, unit: String?) -> some View {
        let row = AnyLayout.row(at: textSize)
        return row {
            Text(title)
            HStack {
                TextField(prompt, text: Binding(get: { texts[field] ?? "" }, set: { texts[field] = $0 }))
                    .keyboardType(field == .birthYear ? .numberPad : .decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focused, equals: field)
                    .accessibilityLabel(title)
                if let unit {
                    Text(unit).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private func message(_ field: Field) -> some View {
        if let message = messages[field] {
            Text(message).foregroundStyle(.red)
        }
    }

    /// The saved value as its field shows it.
    private func stored(_ field: Field) -> String {
        switch field {
        case .goal: SettingsView.fieldString(settings.goalWeight)
        case .birthYear: settings.birthYear.map { String($0) } ?? ""
        case .height: SettingsView.fieldString(settings.heightCm)
        }
    }

    /// Saves a field, or shows why its number is refused. An unchanged one is
    /// left alone.
    private func save(_ field: Field) {
        let text = (texts[field] ?? "").trimmed
        messages[field] = nil
        guard text != stored(field) else { return }
        do {
            // Rounded to one decimal, as the field shows it. Unreadable text
            // isn't a number, so it is refused like one that's out of range.
            let typed = text.isEmpty ? nil : Format.parse(text) ?? .nan
            let value = typed.map { WeightKind.rounded($0) }
            switch field {
            case .goal:
                try database.setGoalWeight(value)
            case .birthYear:
                // -1 for text that isn't a whole number, which is refused.
                try database.setBirthYear(typed.map { Int(exactly: $0) ?? -1 }, today: appState.today)
            case .height:
                try database.setHeight(value)
            }
            texts[field] = field == .birthYear ? text : SettingsView.fieldString(value)
        } catch {
            messages[field] = error.localizedDescription
        }
    }

    /// Back can close the page before a field reports losing focus.
    private func saveOnLeaving() {
        guard settings.weightEnabled else { return }
        Field.allCases.forEach(save)
        let refused = Field.allCases.compactMap { messages[$0] }
        if !refused.isEmpty {
            unsaved = AlertMessage(title: "Not saved", text: refused.joined(separator: "\n"))
        }
    }

    // MARK: Helpers

    private func binding<Value>(_ value: Value, set: @escaping (Value) throws -> Void) -> Binding<Value> {
        Binding(get: { value }, set: { new in perform { try set(new) } })
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

extension Sex {
    var title: String {
        switch self {
        case .male: "Male"
        case .female: "Female"
        }
    }
}

private extension ActivityLevel {
    var title: String {
        switch self {
        case .sedentary: "Sedentary"
        case .light: "Light"
        case .moderate: "Moderate"
        case .veryActive: "Very active"
        case .extraActive: "Extra active"
        }
    }

    var detail: String {
        switch self {
        case .sedentary: "Mostly sitting, such as a desk job or driving"
        case .light: "On your feet some of the day, such as teaching or retail, or light exercise 1–3 days a week"
        case .moderate: "On your feet most of the day, such as nursing or serving tables, or moderate exercise 3–5 days a week"
        case .veryActive: "Physical work, such as construction or farming, or hard exercise 6–7 days a week"
        case .extraActive: "Heavy labour all day, such as forestry or moving furniture, or a physical job plus hard exercise"
        }
    }
}

private extension CalorieSuggestion.Unavailable {
    var text: String {
        switch self {
        case .noGoalWeight: "Enter a goal weight, or set Pace to Maintain weight, to see a suggestion."
        case .noReading: "Add a weight on the Weight tab to see a suggestion."
        case .missingDetails: "Enter your sex, birth year, height and activity to see a suggestion."
        case .tooYoung: "Suggestions are only for adults 19 and older."
        case .goalUnderweight: "This goal is underweight for your height, so Trim doesn't suggest calories for it."
        case .maintenanceTooLow(let minimum):
            "Staying the same weight already takes about \(Format.kcal(minimum)) kcal or less, the lowest Trim suggests."
        }
    }
}
