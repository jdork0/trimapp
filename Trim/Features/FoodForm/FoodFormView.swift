import GRDBQuery
import SwiftUI

/// A line shown at the top of the food form, with its icon.
struct FormNotice: Hashable {
    var text: String
    var systemImage: String

    /// The hint on a search or scan result's first check, before it is saved.
    static let checkFirstUse = FormNotice(
        text: "Check these values against the package or menu, and add any portions you often use, such as “1 cup”.",
        systemImage: "checkmark.circle")

    /// A saved food that the Foods tab keeps under "Logged foods".
    static let inLogged = FormNotice(
        text: "In Logged foods. Swipe it in the list to move it to Foods.",
        systemImage: "tray")

    static func search(_ text: String) -> FormNotice {
        FormNotice(text: text, systemImage: "magnifyingglass")
    }
}

/// The food form: manual create (from M1), first-scan check (M3) and
/// editing a saved food (M2). Fields follow the Canadian label order.
struct FoodFormView: View {
    private enum Refresh {
        case idle, loading
        case failed(String)
    }

    @Environment(\.appDatabase) private var database
    @Environment(\.scanLookup) private var scanLookup
    @Query(SettingsRequest()) private var settings: AppSettings
    @State private var refresh: Refresh = .idle
    @State private var model: FoodFormModel
    /// The draft when the form opened, to tell whether there are unsaved
    /// changes. Kept apart from `model`, which a refresh replaces.
    @State private var openedDraft: FoodDraft?
    @State private var showProblems = false
    @State private var alert: AlertMessage?
    @State private var duplicateID: Int64?
    @FocusState private var focused: Bool

    private let saveTitle: String
    /// Shown at the top, such as "Not found on Open Food Facts".
    private let notice: FormNotice?
    private let onSaved: (Food) -> Void
    private let onOpenSaved: ((Int64) -> Void)?
    private let onLog: (() -> Void)?
    private let onShare: (() -> Void)?

    /// - Parameters:
    ///   - onSaved: called after a successful save.
    ///   - onOpenSaved: called with the existing food's ID when the barcode
    ///     or CNF food is already saved. Nil hides the "Open saved food" button.
    ///   - onLog: called by "Log…", which is off while there are unsaved
    ///     changes, because logging uses the saved food. Nil hides it.
    ///   - onShare: called by "Share…", below "Log…" and off when it is.
    init(
        model: FoodFormModel,
        saveTitle: String = "Save",
        notice: FormNotice? = nil,
        onSaved: @escaping (Food) -> Void,
        onOpenSaved: ((Int64) -> Void)? = nil,
        onLog: (() -> Void)? = nil,
        onShare: (() -> Void)? = nil
    ) {
        _model = State(initialValue: model)
        _openedDraft = State(initialValue: model.draft())
        self.saveTitle = saveTitle
        self.notice = notice
        self.onSaved = onSaved
        self.onOpenSaved = onOpenSaved
        self.onLog = onLog
        self.onShare = onShare
    }

    var body: some View {
        @Bindable var model = model
        ThemedForm {
            if let notice {
                Section {
                    Label(notice.text, systemImage: notice.systemImage)
                        .foregroundStyle(.secondary)
                }
            }

            if let onLog {
                let hasChanges = model.hasChanges(since: openedDraft)
                Section {
                    Button("Log…", action: onLog).disabled(hasChanges)
                    if let onShare {
                        Button("Share…", action: onShare).disabled(hasChanges)
                    }
                } footer: {
                    if hasChanges {
                        Text(onShare == nil
                             ? "Save your changes to log this food." : "Save your changes to log or share this food.")
                    }
                }
            }

            Section {
                TextField("Name", text: $model.name)
                    .focused($focused)
                TextField("Brand (optional)", text: $model.brand)
                    .focused($focused)
                if let barcode = model.barcode {
                    LabeledContent("Barcode", value: barcode)
                }
            }

            if model.foodID != nil, let barcode = model.barcode {
                refreshSection(barcode: barcode)
            }

            Section {
                TextField("Serving, such as “1 bar”", text: $model.servingLabel)
                    .focused($focused)
                HStack {
                    TextField("Amount (optional)", text: $model.servingAmount)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                    Picker("Unit", selection: $model.servingUnit) {
                        Text("g").tag(Basis.g)
                        Text("mL").tag(Basis.ml)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                }
            } header: {
                Text("Serving")
            } footer: {
                Text(servingFooter)
            }

            Section {
                ForEach(FoodFormModel.Field.allCases.filter(model.isShown), id: \.self) { field in
                    numberRow(field, text: binding(for: field))
                    if field == .kcal {
                        calorieNotes
                    }
                }
            } header: {
                Text(model.valuesHeader)
            }

            if model.basis != .serving {
                extraPortionsSection
            }

            if let foodID = model.foodID {
                // Saving changes only the saved food; past entries keep their copies.
                OlderEntriesRows(foodID: foodID)
            }

            if showProblems, !model.problems.isEmpty {
                Section {
                    ForEach(model.problems, id: \.self) { problem in
                        Text(problem).foregroundStyle(.red)
                    }
                }
            }
        }
        // For a saved food only: a new one shows every nutrient. Hidden
        // nutrients keep their stored values; see `FoodFormModel`.
        .onChange(of: settings.visibleNutrients, initial: true) { _, visible in
            model.visibleNutrients = Set(visible)
        }
        .navigationTitle(model.foodID == nil ? "New food" : "Edit food")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saveTitle, action: save)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if focused {
                keyboardBar
            }
        }
        .alert(item: $alert) { message in
            Alert(title: Text(message.title), message: Text(message.text))
        }
        .alert("This food is already saved", isPresented: duplicateBinding) {
            if let onOpenSaved, let duplicateID {
                Button("Open saved food") { onOpenSaved(duplicateID) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// Done, above the keyboard: the number pad has no return key. A bar of
    /// its own, not a keyboard toolbar item, because that floats over the
    /// form and covers the value being typed.
    private var keyboardBar: some View {
        HStack {
            Spacer()
            Button("Done") { focused = false }
                .fontWeight(.semibold)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: Rows

    private func numberRow(_ field: FoodFormModel.Field, text: Binding<String>) -> some View {
        HStack {
            Text(field.title)
                .padding(.leading, field.nutrientField?.isIndented == true ? 16 : 0)
            TextField(field == .kcal ? "Required" : "Unknown", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focused)
            Text(field.unit).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var calorieNotes: some View {
        if case .mismatch(let stated, let computed) = model.warning {
            Text("Calories (\(Format.kcal(stated))) don't match the macros (\(Format.kcal(computed)) kcal). Check the label.")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        if model.notes.contains(.convertedFromKJ) {
            Text("Converted from kJ").font(.footnote).foregroundStyle(.secondary)
        }
        if model.notes.contains(.perServingDerived) {
            Text("Per-100 values calculated from per-serving values").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func refreshSection(barcode: String) -> some View {
        Section {
            Button {
                Task { await refresh(key: barcode) }
            } label: {
                HStack {
                    Text("Refresh from Open Food Facts")
                    if case .loading = refresh {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled({ if case .loading = refresh { true } else { false } }())
        } footer: {
            if case .failed(let message) = refresh {
                Text(message).foregroundStyle(.red)
            }
        }
    }

    private var extraPortionsSection: some View {
        Section {
            ForEach($model.extraPortions) { $row in
                HStack {
                    TextField("Label, such as “1 cup”", text: $row.label)
                        .focused($focused)
                    TextField("Amount", text: $row.amount)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .focused($focused)
                    Text(model.servingUnit.baseUnitLabel ?? "g").foregroundStyle(.secondary)
                }
            }
            .onDelete { model.extraPortions.remove(atOffsets: $0) }
            Button("Add portion") { model.extraPortions.append(.init()) }
        } header: {
            Text("More portions")
        }
    }

    private var servingFooter: String {
        if model.hasServingAmount, model.loadedPer100 {
            return "Values you haven't changed are converted to this serving. Check them against the label."
        }
        if model.hasServingAmount {
            return "Type the values for this serving, as printed on the label."
        }
        if model.loadedPer100 {
            return "Values are per 100 \(model.servingUnit.baseUnitLabel ?? "g"). Fill in a serving to see and type values per serving instead."
        }
        return "Without an amount, the food is logged in servings only."
    }

    // MARK: Actions

    private func binding(for field: FoodFormModel.Field) -> Binding<String> {
        Binding(get: { model.values[field] ?? "" }, set: { model.values[field] = $0 })
    }

    private var duplicateBinding: Binding<Bool> {
        Binding(get: { duplicateID != nil }, set: { if !$0 { duplicateID = nil } })
    }

    /// Loads Open Food Facts' values into the form. Nothing is saved until
    /// Save; leaving the screen keeps the food as it was.
    private func refresh(key: String) async {
        refresh = .loading
        switch await scanLookup.refresh(key: key) {
        case .found(let fresh):
            model = model.refreshed(with: fresh)
            refresh = .idle
        case .notFound:
            refresh = .failed("Not found on Open Food Facts. The values are unchanged.")
        case .networkError:
            refresh = .failed("Network error — couldn't reach Open Food Facts. The values are unchanged.")
        }
    }

    private func save() {
        guard model.problems.isEmpty else {
            showProblems = true
            return
        }
        do {
            onSaved(try model.save(to: database))
        } catch AppDatabaseError.duplicate(let existingID) {
            duplicateID = existingID
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
