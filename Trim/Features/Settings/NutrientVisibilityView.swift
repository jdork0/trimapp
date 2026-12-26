import GRDBQuery
import SwiftUI

/// Settings → Nutrients: tracking and, while it is on, one switch for each
/// nutrient beyond calories and macros, with Show all and Hide all above them
/// for picking out a few, and Health Canada's targets. A hidden nutrient is
/// still saved with each food and entry, so showing it again shows its history.
struct NutrientVisibilityView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @Environment(\.dynamicTypeSize) private var textSize
    @Query(SettingsRequest()) private var settings: AppSettings

    /// Shown by Settings, because this page has closed by the time a birth year
    /// left in its field turns out to be refused.
    @Binding var unsaved: AlertMessage?

    @State private var birthYearText = ""
    @State private var birthYearMessage: String?
    @FocusState private var birthYearFocused: Bool
    @State private var alert: AlertMessage?

    var body: some View {
        ThemedList {
            Section {
                Toggle("Track nutrients", isOn: trackingBinding)
            } footer: {
                Text("Adds a Nutrients screen to each day and meal, and shows more nutrients when you edit a saved food.")
            }
            if settings.nutrientsEnabled {
                targetSection
                shownSections
            }
        }
        .navigationTitle("Nutrients")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
        .toolbar {
            // Not in `.keyboard`, as in `SettingsView`.
            if birthYearFocused {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { birthYearFocused = false }
                }
            }
        }
        .alert(item: $alert) { message in
            Alert(title: Text(message.title), message: Text(message.text))
        }
        .onAppear(perform: showStoredBirthYear)
        .onChange(of: settings.birthYear) {
            if !birthYearFocused { showStoredBirthYear() }
        }
        .onChange(of: birthYearFocused) { _, isFocused in
            if !isFocused { saveBirthYear() }
        }
        .onDisappear {
            // Back can close the page before the field reports losing focus.
            saveBirthYear()
            if let birthYearMessage {
                unsaved = AlertMessage(title: "Not saved", text: birthYearMessage)
            }
        }
    }

    // MARK: Targets

    private var targetSection: some View {
        Section {
            Toggle("Show daily targets", isOn: targetsBinding)
            if settings.nutrientTargetsEnabled {
                Picker("Sex", selection: Binding(
                    get: { settings.sex },
                    set: { sex in perform { try database.setSex(sex) } })
                ) {
                    Text("Not set").tag(Sex?.none)
                    ForEach(Sex.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                let row = AnyLayout.row(at: textSize)
                row {
                    Text("Birth year")
                    TextField("Not set", text: $birthYearText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .focused($birthYearFocused)
                        .accessibilityLabel("Birth year")
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let birthYearMessage {
                    Text(birthYearMessage).foregroundStyle(.red)
                }
                if settings.nutrientTargetsEnabled {
                    if settings.sex == nil || settings.birthYear == nil {
                        Text("Enter your sex and birth year to see targets.")
                    } else if settings.nutrientTargets(inYear: appState.today.year).isEmpty {
                        Text("Targets are only for adults 19 and older.")
                    }
                }
                Text("Adds daily amounts for your age and sex.")
            }
        }
    }

    private var targetsBinding: Binding<Bool> {
        Binding(
            get: { settings.nutrientTargetsEnabled },
            set: { enabled in
                perform { try database.setNutrientTargetsEnabled(enabled) }
                dropBirthYearEdit()
            })
    }

    private func showStoredBirthYear() {
        birthYearText = settings.birthYear.map { String($0) } ?? ""
        birthYearMessage = nil
    }

    /// The field is about to be hidden or shown: whatever is typed is dropped.
    private func dropBirthYearEdit() {
        showStoredBirthYear()
        birthYearFocused = false
    }

    private func saveBirthYear() {
        let text = birthYearText.trimmed
        birthYearMessage = nil
        guard text != settings.birthYear.map({ String($0) }) ?? "" else { return }
        do {
            // -1 for text that isn't a whole number, which is refused.
            let year = text.isEmpty ? nil : Format.parse(text).flatMap { Int(exactly: $0) } ?? -1
            try database.setBirthYear(year, today: appState.today)
        } catch {
            birthYearMessage = error.localizedDescription
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }

    @ViewBuilder private var shownSections: some View {
        Section {
            Button("Show all") { setAll(hidden: false) }
                .disabled(settings.hiddenNutrients.isEmpty)
            Button("Hide all") { setAll(hidden: true) }
                .disabled(settings.hiddenNutrients.count == NutrientField.allCases.count)
        }
        Section {
            ForEach(NutrientField.allCases, id: \.self) { field in
                if let heading = Self.heading(above: field) {
                    // Not a switch: fat and carbohydrate are always shown.
                    Text(heading)
                }
                Toggle(isOn: binding(for: field)) {
                    Text(field.title)
                        .padding(.leading, field.isIndented ? 16 : 0)
                }
            }
        } footer: {
            Text("Hidden nutrients are left off the Nutrients screens and the form for saved foods, but are still saved. A new food always shows every nutrient.")
        }
    }

    private var trackingBinding: Binding<Bool> {
        Binding(
            get: { settings.nutrientsEnabled },
            set: { enabled in
                perform { try database.setNutrientsEnabled(enabled) }
                dropBirthYearEdit()
            })
    }

    /// The always-shown line the indented nutrients belong to, above the
    /// first of them, as on the label.
    static func heading(above field: NutrientField) -> String? {
        switch field {
        case .saturatedFat: "Fat"
        case .fibre: "Carbohydrate"
        default: nil
        }
    }

    private func setAll(hidden: Bool) {
        do {
            try database.setAllNutrientsHidden(hidden)
        } catch {
            alert = AlertMessage(error: error)
        }
    }

    private func binding(for field: NutrientField) -> Binding<Bool> {
        Binding(
            get: { !settings.hiddenNutrients.contains(field) },
            set: { shown in
                do {
                    try database.setNutrientHidden(field, hidden: !shown)
                } catch {
                    alert = AlertMessage(error: error)
                }
            })
    }
}
