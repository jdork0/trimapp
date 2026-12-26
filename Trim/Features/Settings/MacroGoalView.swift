import GRDBQuery
import SwiftUI

/// Settings → Macro goals: the share of the daily calorie goal for protein, fat
/// and carbs. The three are saved together, once they add up to 100%.
struct MacroGoalView: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.dynamicTypeSize) private var textSize
    @Query(SettingsRequest()) private var settings: AppSettings

    /// Shown by Settings, because this page has closed by the time the
    /// percentages turn out not to add up.
    @Binding var unsaved: AlertMessage?

    private enum Field: CaseIterable, Hashable {
        case protein, fat, carbs

        var title: String {
            switch self {
            case .protein: "Protein"
            case .fat: "Fat"
            case .carbs: "Carbs"
            }
        }

        var percent: KeyPath<MacroGoals, Int> {
            switch self {
            case .protein: \.protein
            case .fat: \.fat
            case .carbs: \.carbs
            }
        }

        var grams: KeyPath<MacroGrams, Double> {
            switch self {
            case .protein: \.protein
            case .fat: \.fat
            case .carbs: \.carbs
            }
        }
    }

    @State private var texts: [Field: String] = [:]
    @FocusState private var focused: Field?
    @State private var alert: AlertMessage?

    var body: some View {
        ThemedForm {
            Section {
                Toggle("Set macro goals", isOn: enabledBinding)
            } footer: {
                Text("Splits your daily calorie goal between protein, fat and carbs, and shows each day's targets in grams. Exercise doesn't change them.")
            }
            if settings.macroGoals != nil {
                splitSection
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Macro goals")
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
        .onAppear { showStored(settings.macroGoals) }
        .onChange(of: settings.macroGoals) { _, goals in
            if focused == nil { showStored(goals) }
        }
        .onChange(of: focused) { old, _ in
            if old != nil { save() }
        }
        .onDisappear(perform: saveOnLeaving)
    }

    private var splitSection: some View {
        Section {
            ForEach(Field.allCases, id: \.self) { percentRow($0) }
            LabeledContent("Total") {
                Text(total.map { "\($0)%" } ?? "–")
                    .foregroundStyle(typed == nil ? .red : .secondary)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if typed == nil {
                    Text(problem).foregroundStyle(.red)
                }
                if settings.goalKcal == nil {
                    Text("Set a daily goal in Settings to see the targets in grams.")
                }
                Text("Quick adds, and the alcohol in drinks, add calories but no macros.")
            }
        }
    }

    private func percentRow(_ field: Field) -> some View {
        let row = AnyLayout.row(at: textSize)
        return row {
            Text(field.title)
            HStack {
                TextField("0", text: Binding(get: { texts[field] ?? "" }, set: { texts[field] = $0 }))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focused, equals: field)
                    .accessibilityLabel("\(field.title) percentage")
                Text("%").foregroundStyle(.secondary)
                if let goal = settings.goalKcal, let typed {
                    Text("\(Format.whole(typed.grams(forKcal: goal)[keyPath: field.grams])) g")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(minWidth: 64, alignment: .trailing)
                }
            }
        }
    }

    // MARK: What is typed

    /// The three percentages, or nil when one isn't a whole number from 0 to
    /// 100.
    private var percentages: [Field: Int]? {
        var result: [Field: Int] = [:]
        for field in Field.allCases {
            guard let value = Format.parse(texts[field] ?? ""), let percent = Int(exactly: value),
                  (0...100).contains(percent)
            else { return nil }
            result[field] = percent
        }
        return result
    }

    private var total: Int? {
        percentages.map { $0.values.reduce(0, +) }
    }

    /// Nil unless the three can be saved.
    private var typed: MacroGoals? {
        guard let percentages, let protein = percentages[.protein], let fat = percentages[.fat],
              let carbs = percentages[.carbs]
        else { return nil }
        let goals = MacroGoals(protein: protein, fat: fat, carbs: carbs)
        return goals.isValid ? goals : nil
    }

    private var problem: String {
        guard let total else { return "Enter a whole percentage from 0 to 100 for each one." }
        return "These add up to \(total)%. They're saved once they add up to 100%."
    }

    // MARK: Saving

    /// Off drops anything still being typed.
    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settings.macroGoals != nil },
            set: { on in
                let goals = on ? MacroGoals.starting : nil
                perform { try database.setMacroGoals(goals) }
                focused = nil
                showStored(goals)
            })
    }

    private func showStored(_ goals: MacroGoals?) {
        texts = goals.map { goals in
            Dictionary(uniqueKeysWithValues: Field.allCases.map { ($0, String(goals[keyPath: $0.percent])) })
        } ?? [:]
    }

    /// Saves what is typed if it adds up, and otherwise leaves the stored split
    /// alone. The database is asked whether macro goals are on, because
    /// `settings` can lag behind the switch, and a field losing focus would
    /// then turn them on again.
    private func save() {
        guard let typed else { return }
        perform {
            guard let stored = try database.settings().macroGoals, stored != typed else { return }
            try database.setMacroGoals(typed)
        }
    }

    /// Back can close the page before a field reports losing focus.
    private func saveOnLeaving() {
        guard (try? database.settings().macroGoals) != nil else { return }
        if typed == nil {
            unsaved = AlertMessage(title: "Not saved", text: problem)
        } else {
            save()
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
