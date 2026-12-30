import GRDBQuery
import SwiftUI
import UniformTypeIdentifiers

/// Daily goal, goal weight, a page for each tracker, alcohol, meal slots, everyday meals, week start, theme and
/// accent colour, export, import and undo, the signing expiry, and factory reset.
struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @Environment(\.backupService) private var backup
    @Environment(\.cnfDatabase) private var cnf
    @Query(SettingsRequest()) private var settings: AppSettings

    @AppStorage("lastExportDate") private var lastExportTimestamp: Double = 0

    @State private var goalText = ""
    @State private var goalMessage: String?
    /// For Done, saving when the goal loses focus, and refreshing its text
    /// only while it isn't being edited.
    @FocusState private var goalFocused: Bool

    @State private var exportFile: ExportFile?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var candidate: ImportCandidate?
    @State private var isConfirmingUndo = false
    @State private var isConfirmingReset = false
    @State private var alert: AlertMessage?

    var body: some View {
        NavigationStack {
            ThemedForm {
                goalSection
                trackingSection
                diarySection
                Section {
                    ThemePicker()
                } header: {
                    BoxedSectionHeader { Text("Appearance").fontWeight(.bold) }
                }
                dataSection
                buildSection
                if cnf == nil {
                    Section {
                        Text("Canadian Nutrient File unavailable")
                            .foregroundStyle(.secondary)
                            .boxedRow(isFirst: true, isLast: true)
                    } header: {
                        UntitledBoxHeader()
                    }
                }
                Section {
                    NavigationLink("About") { AboutView() }
                        .boxedRow(isFirst: true, isLast: true)
                } header: {
                    UntitledBoxHeader()
                }
                resetSection
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Settings")
            .toolbar {
                // In the navigation bar rather than `.keyboard`: the keyboard
                // accessory often doesn't appear on first focus, and the
                // decimal pad has no return key to dismiss it otherwise.
                if goalFocused {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { goalFocused = false }
                    }
                }
            }
            .sheet(item: $candidate) { candidate in
                ImportReviewSheet(candidate: candidate) { error in
                    alert = AlertMessage(error: error)
                }
            }
            .alert(item: $alert) { message in
                Alert(title: Text(message.title), message: Text(message.text))
            }
            .onAppear {
                goalText = Self.fieldString(settings.goalKcal)
                goalMessage = nil
            }
            .onChange(of: settings.goalKcal) { _, goal in
                if !goalFocused {
                    goalText = Self.fieldString(goal)
                    goalMessage = nil
                }
            }
            .onChange(of: goalFocused) { _, isFocused in
                if !isFocused { saveGoal() }
            }
        }
    }

    // MARK: Sections

    private var goalSection: some View {
        Section {
            HStack {
                Text("Daily goal")
                TextField("None", text: $goalText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($goalFocused)
                Text("kcal").foregroundStyle(.secondary)
            }
            .boxedRow(isFirst: true, isLast: false)
            NavigationLink { MacroGoalView(unsaved: $alert) } label: {
                LabeledContent("Macro goals", value: settings.macroGoals.map { "\($0.protein) / \($0.fat) / \($0.carbs)" } ?? "Off")
                    .accessibilityValue(settings.macroGoals.map {
                        "\($0.protein)% protein, \($0.fat)% fat, \($0.carbs)% carbs"
                    } ?? "Off")
            }
            .boxedRow(isFirst: false, isLast: false)
            NavigationLink { WeightGoalView(unsaved: $alert) } label: {
                LabeledContent("Goal weight", value: goalWeightText)
            }
            .boxedRow(isFirst: false, isLast: true)
        } header: {
            BoxedSectionHeader { Text("Goals").fontWeight(.bold) }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let goalMessage {
                    Text(goalMessage).foregroundStyle(.red)
                }
                Text("A changed daily or macro goal applies from today.")
            }
        }
    }

    /// "Off" while weight isn't tracked, though the goal is kept.
    private var goalWeightText: String {
        guard settings.weightEnabled else { return "Off" }
        return settings.goalWeight.map { Format.weight($0) } ?? "None"
    }

    /// Each tracker's switches and explanation are on its own page. Alcohol has
    /// one switch, so it stays here.
    private var trackingSection: some View {
        Section {
            trackerLink("Exercise", isOn: settings.exerciseMode != .off) { ExerciseSettingsView(unsaved: $alert) }
                .boxedRow(isFirst: true, isLast: false)
            trackerLink("Weight", isOn: settings.weightEnabled) { WeightSettingsView() }
                .boxedRow(isFirst: false, isLast: false)
            trackerLink("Nutrients", isOn: settings.nutrientsEnabled) { NutrientVisibilityView(unsaved: $alert) }
                .boxedRow(isFirst: false, isLast: false)
            Toggle("Track alcohol", isOn: alcoholBinding)
                .boxedRow(isFirst: false, isLast: true)
        } header: {
            BoxedSectionHeader { Text("Tracking").fontWeight(.bold) }
        } footer: {
            Text("A standard drink is 17.05 mL of pure alcohol, such as a 341 mL beer at 5%.")
        }
    }

    private func trackerLink(
        _ title: String, isOn: Bool, @ViewBuilder destination: () -> some View
    ) -> some View {
        NavigationLink(destination: destination) {
            LabeledContent(title, value: isOn ? "On" : "Off")
        }
    }

    private var diarySection: some View {
        Section {
            NavigationLink("Meal slots") { MealSlotsView() }
                .boxedRow(isFirst: true, isLast: false)
            NavigationLink("Everyday meals") { EverydayMealsView() }
                .boxedRow(isFirst: false, isLast: false)
            Picker("Week starts", selection: weekStartBinding) {
                Text("7 days ago").tag(WeekStart.rolling)
                ForEach(WeekStart.weekdays(firstWeekday: Calendar.current.firstWeekday), id: \.self) { start in
                    // `weekdays` never returns `.rolling`, so every case has a weekday.
                    Text(Self.weekdayName(start.weekday!)).tag(start)
                }
            }
            .redrawnWithAccent()
            .boxedRow(isFirst: false, isLast: true)
        } header: {
            BoxedSectionHeader { Text("Diary").fontWeight(.bold) }
        } footer: {
            Text("The Week tab shows the 7 days ending today, or the calendar week that starts on this day.")
        }
    }

    /// "Monday", in the phone's language, for Gregorian weekday `weekday`
    /// (1 = Sunday).
    private static func weekdayName(_ weekday: Int) -> String {
        Calendar.current.standaloneWeekdaySymbols[weekday - 1]
    }

    private var dataSection: some View {
        Section {
            Button("Export…", action: startExport)
                .fileExporter(
                    isPresented: $isExporting,
                    document: exportFile,
                    contentTypes: [.data],
                    defaultFilename: exportFile?.url.lastPathComponent,
                    onCompletion: finishExport,
                    onCancellation: { removeExportFolder() })
                .boxedRow(isFirst: true, isLast: false)

            Button("Import…") { isImporting = true }
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [.data], onCompletion: startImport)
                .boxedRow(isFirst: false, isLast: false)

            if backup.hasUndoSnapshot {
                Button("Undo last import", role: .destructive) { isConfirmingUndo = true }
                    .confirmationDialog(
                        "Restore the data from before the last import? Anything logged since then will be lost.",
                        isPresented: $isConfirmingUndo,
                        titleVisibility: .visible
                    ) {
                        Button("Restore", role: .destructive, action: undoImport)
                    }
                    .boxedRow(isFirst: false, isLast: false)
            }

            LabeledContent("Last export", value: lastExportText)
                .boxedRow(isFirst: false, isLast: true)
        } header: {
            BoxedSectionHeader { Text("Data").fontWeight(.bold) }
        }
    }

    /// Hidden when the app can't read the date, as in the Simulator.
    @ViewBuilder private var buildSection: some View {
        if let expiry = appState.signingExpiry {
            Section {
                LabeledContent("Signing expires", value: expiry.formatted(date: .abbreviated, time: .omitted))
                    .boxedRow(isFirst: true, isLast: true)
            } header: {
                BoxedSectionHeader { Text("This build").fontWeight(.bold) }
            }
        }
    }

    private var resetSection: some View {
        Section {
            Button("Factory reset…", role: .destructive) {
                // Saves a number still being edited now, not after the reset.
                goalFocused = false
                isConfirmingReset = true
            }
            // An alert, not a confirmation dialog: it always has a Cancel button.
            .alert("Erase all data and settings?", isPresented: $isConfirmingReset) {
                Button("Erase everything", role: .destructive, action: factoryReset)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your diary, weight readings, saved foods, meals and recipes will be deleted, and every setting goes back to its default. This can't be undone. If you might want the data back, export it first. Files you've exported are kept.")
            }
            .boxedRow(isFirst: true, isLast: true)
        } header: {
            UntitledBoxHeader()
        } footer: {
            Text("Deletes all your data and puts every setting back to its default.")
        }
    }

    // MARK: Goal and switches

    private var weekStartBinding: Binding<WeekStart> {
        Binding(
            get: { settings.weekStart },
            set: { start in perform { try database.setWeekStart(start) } })
    }

    private var alcoholBinding: Binding<Bool> {
        Binding(
            get: { settings.alcoholEnabled },
            set: { enabled in perform { try database.setAlcoholEnabled(enabled) } })
    }

    private func saveGoal() {
        switch Self.typedGoal(goalText) {
        case .none:
            goalMessage = nil
            perform { try database.setGoal(nil) }
        case .refused(let message):
            goalMessage = message
        case .value(let value):
            goalMessage = nil
            perform { try database.setGoal(value) }
            goalText = Self.fieldString(value)
        }
    }

    // MARK: Export

    private func startExport() {
        perform {
            exportFile = ExportFile(url: try backup.export())
            isExporting = true
        }
    }

    private func finishExport(_ result: Result<URL, any Error>) {
        switch result {
        case .success:
            lastExportTimestamp = Date.now.timeIntervalSince1970
        case .failure(let error):
            alert = AlertMessage(error: error)
        }
        removeExportFolder()
    }

    private func removeExportFolder() {
        if let exportFile {
            try? FileManager.default.removeItem(at: exportFile.url.deletingLastPathComponent())
        }
        exportFile = nil
    }

    // MARK: Import and undo

    private func startImport(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url):
            Task {
                do {
                    candidate = try await backup.inspect(pickedURL: url)
                } catch {
                    alert = AlertMessage(error: error)
                }
            }
        case .failure(let error):
            alert = AlertMessage(error: error)
        }
    }

    private func undoImport() {
        perform {
            try backup.undoLastImport()
            appState.dataReplaced()
        }
    }

    // MARK: Factory reset

    private func factoryReset() {
        do {
            try backup.factoryReset()
        } catch {
            alert = AlertMessage(title: "Couldn't reset", error: error)
            return
        }
        BackupService.removeTemporaryFiles(in: .temporaryDirectory)
        // Copies of shared files, which older iOS versions put here. They are
        // deleted when read, so this is for one that was cut short.
        BackupService.removeTemporaryFiles(in: .documentsDirectory.appending(path: "Inbox"))
        if let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removeAllValues(inDomain: domain)
        }
        // After the values are removed, or its flag would go with them. A
        // failure leaves exercise on, which the welcome screen shows.
        try? Welcome.startAgain(database)
        appState.factoryReset()
    }

    // MARK: Helpers

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }

    private var lastExportText: String {
        guard lastExportTimestamp > 0 else { return "Never" }
        return Date(timeIntervalSince1970: lastExportTimestamp).formatted(date: .abbreviated, time: .shortened)
    }

    /// A number setting put back into its text field, or "" when unset.
    static func fieldString(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) } ?? ""
    }

    /// What the text in a daily goal field means.
    enum TypedGoal: Equatable {
        case none, value(Double), refused(String)
    }

    /// Reads a daily goal field, here and on the welcome screen.
    static func typedGoal(_ text: String) -> TypedGoal {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return .none }
        // Saved as the field shows it (one decimal at most), so tapping in
        // and out later parses the same goal and adds no history row.
        // Through the same format, not `rounded()`: it rounds a final 5 to
        // the even digit. Checked after rounding, so 0.04 (shown as 0) is
        // refused here rather than by the database.
        guard let typed = Format.parse(text), let value = Format.parse(fieldString(typed)), value > 0 else {
            return .refused("Enter a goal above 0")
        }
        return .value(value)
    }
}

/// One alert for every error a Settings action can raise. Import errors
/// keep their own messages.
struct AlertMessage: Identifiable {
    let id = UUID()
    let title: String
    let text: String

    init(error: any Error) {
        title = if error is ImportError {
            "Couldn't import"
        } else if case AppDatabaseError.usedInRecipes = error {
            "Couldn't delete"
        } else {
            "Couldn't save"
        }
        text = error.localizedDescription
    }

    init(title: String, error: any Error) {
        self.init(title: title, text: error.localizedDescription)
    }

    init(title: String, text: String) {
        self.title = title
        self.text = text
    }
}

/// Wraps an exported file for `fileExporter`.
struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    static let writableContentTypes: [UTType] = [.data]

    let url: URL

    init(url: URL) {
        self.url = url
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.featureUnsupported)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url, options: .immediate)
    }
}
