import GRDBQuery
import SwiftUI

/// Settings → Exercise: tracking, how it adds to the budget, and workouts and
/// steps from Apple Health.
struct ExerciseSettingsView: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.healthSync) private var health
    @Environment(\.stepSync) private var steps
    @Query(SettingsRequest()) private var settings: AppSettings

    /// Shown by Settings, because this page has closed by the time a number
    /// left in a field turns out to be refused.
    @Binding var unsaved: AlertMessage?

    /// The number fields, for focus: Done, saving when a field loses focus,
    /// and refreshing a field's text only while it isn't being edited.
    private enum Field: Hashable {
        case percent, max, baseline, stepGoal
    }

    @State private var percentText = ""
    @State private var percentMessage: String?
    @State private var maxText = ""
    @State private var maxMessage: String?
    @State private var baselineText = ""
    @State private var baselineMessage: String?
    @State private var goalText = ""
    @State private var goalMessage: String?
    /// Turning steps on asks for a goal first. Cancel leaves them off.
    @State private var askingForGoal = false
    @State private var newGoalText = ""
    @FocusState private var focused: Field?
    /// Apple Health is on, but this phone has never asked for access.
    @State private var needsAccess = false
    /// The same for steps, which ask separately.
    @State private var stepsNeedAccess = false
    @State private var alert: AlertMessage?

    var body: some View {
        ThemedForm {
            exerciseSection
            if settings.exerciseMode != .off, health.isAvailable {
                healthSection
                stepsSection
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Exercise")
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
        .alert("Daily step goal", isPresented: $askingForGoal) {
            TextField("No goal", text: $newGoalText)
                .keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Turn on steps", action: turnOnSteps)
        } message: {
            Text("Optional. It doesn't change your calories.")
        }
        .onAppear {
            percentText = SettingsView.fieldString(settings.exercisePercent)
            percentMessage = nil
            maxText = SettingsView.fieldString(settings.exerciseMaxKcal)
            maxMessage = nil
            baselineText = SettingsView.fieldString(Double(settings.stepBaseline))
            baselineMessage = nil
            goalText = Self.goalString(settings.stepGoal)
            goalMessage = nil
        }
        .onChange(of: settings.stepGoal) { _, goal in
            if focused != .stepGoal {
                goalText = Self.goalString(goal)
            }
        }
        .onChange(of: settings.stepBaseline) { _, steps in
            if focused != .baseline {
                baselineText = SettingsView.fieldString(Double(steps))
            }
        }
        .onChange(of: settings.exercisePercent) { _, percent in
            if focused != .percent {
                percentText = SettingsView.fieldString(percent)
            }
        }
        .onChange(of: settings.exerciseMaxKcal) { _, kcal in
            if focused != .max {
                maxText = SettingsView.fieldString(kcal)
            }
        }
        .onChange(of: focused) { old, _ in
            // Moving straight to another field also saves the one left.
            switch old {
            case .percent: savePercent()
            case .max: saveMax()
            case .baseline: saveBaseline()
            case .stepGoal: saveGoal()
            case nil: break
            }
        }
        .onDisappear(perform: saveOnLeaving)
    }

    /// Back can close the page before a field reports losing focus. Fields that
    /// weren't changed are left alone.
    private func saveOnLeaving() {
        if percentText != SettingsView.fieldString(settings.exercisePercent) { savePercent() }
        if maxText != SettingsView.fieldString(settings.exerciseMaxKcal) { saveMax() }
        if baselineText != SettingsView.fieldString(Double(settings.stepBaseline)) { saveBaseline() }
        if goalText != Self.goalString(settings.stepGoal) { saveGoal() }
        let messages = [percentMessage, maxMessage, baselineMessage, goalMessage].compactMap { $0 }
        if !messages.isEmpty {
            unsaved = AlertMessage(title: "Not saved", text: messages.joined(separator: "\n"))
        }
    }

    // MARK: Sections

    private var exerciseSection: some View {
        Section {
            Toggle("Track exercise", isOn: trackExerciseBinding)
            if settings.exerciseMode != .off {
                Toggle("Add exercise to budget", isOn: exerciseBinding)
            }
            // Hidden, not cleared, when exercise doesn't add to the budget.
            if settings.exerciseMode == .addsToBudget {
                HStack {
                    Text("Count")
                    TextField("All", text: $percentText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focused, equals: .percent)
                    Text("% of exercise").foregroundStyle(.secondary)
                }
                HStack {
                    Text("Add at most")
                    TextField("No limit", text: $maxText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focused, equals: .max)
                    Text("kcal").foregroundStyle(.secondary)
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if settings.exerciseMode == .addsToBudget {
                    ForEach([percentMessage, maxMessage].compactMap { $0 }, id: \.self) { message in
                        Text(message).foregroundStyle(.red)
                    }
                }
                if settings.exerciseMode == .off {
                    Text("Exercise is hidden, on past days too. Exercise you've logged is kept.")
                } else if settings.exerciseMode == .addsToBudget {
                    Text("Count and Add at most limit how much exercise adds to the budget. The percentage applies first. Changes here also affect past days.")
                } else {
                    Text("Exercise is logged but doesn't change the budget. Changes here also affect past days.")
                }
                if settings.exerciseMode == .addsToBudget, let goal = settings.goalKcal, let max = settings.exerciseMaxKcal {
                    Text("Goal can reach \(Format.kcal(goal + max)) kcal.")
                }
            }
        }
    }

    private var healthSection: some View {
        Section {
            Toggle("Add workouts from Apple Health", isOn: healthBinding)
            if settings.healthSince != nil, needsAccess {
                Button("Allow access to Apple Health") {
                    askHealth {
                        try await health.requestAccess()
                        // Leaves the new workouts out of the steps.
                        try? await steps.sync()
                    }
                }
            }
        } footer: {
            // Never "Connected": Health doesn't say whether access was allowed.
            if settings.healthSince != nil {
                Text("Turning this off keeps the workouts already added.")
            } else {
                Text("Workouts from today on are added when you open Trim.")
            }
        }
        .task(id: settings.healthSince) { await checkAccess() }
    }

    private var stepsSection: some View {
        Section {
            Toggle("Add steps from Apple Health", isOn: stepsBinding)
            if settings.stepsSince != nil {
                HStack {
                    Text("Count steps above")
                    TextField(SettingsView.fieldString(Double(StepMath.defaultBaseline)), text: $baselineText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focused, equals: .baseline)
                }
                HStack {
                    Text("Daily step goal")
                    TextField("None", text: $goalText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focused, equals: .stepGoal)
                }
                if stepsNeedAccess {
                    Button("Allow access to Apple Health") {
                        askHealth { try await steps.requestAccess() }
                    }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if settings.stepsSince != nil {
                    ForEach([baselineMessage, goalMessage].compactMap { $0 }, id: \.self) { message in
                        Text(message).foregroundStyle(.red)
                    }
                }
                if settings.stepsSince != nil {
                    Text("Your calorie goal already covers some walking, so only steps above the first number add calories. Steps during workouts in Trim aren't counted, and the calories of exercise you enter are taken off.")
                    Text("Turning this off hides the steps already added.")
                } else {
                    Text("Steps from today on are added when you open Trim, with calories for the ones above a number you choose.")
                }
            }
        }
        .task(id: settings.stepsSince) { await checkAccess() }
    }

    // MARK: Saving

    /// Turning tracking back on always adds exercise to the budget: `off`
    /// replaces the mode, so an earlier "tracked only" isn't remembered.
    private var trackExerciseBinding: Binding<Bool> {
        Binding(
            get: { settings.exerciseMode != .off },
            set: { track in perform { try database.setExerciseMode(track ? .addsToBudget : .off) } })
    }

    private var exerciseBinding: Binding<Bool> {
        Binding(
            get: { settings.exerciseMode == .addsToBudget },
            set: { adds in perform { try database.setExerciseMode(adds ? .addsToBudget : .trackedOnly) } })
    }

    private var healthBinding: Binding<Bool> {
        Binding(
            get: { settings.healthSince != nil },
            set: { on in
                if on {
                    askHealth {
                        try await health.turnOn()
                        // Leaves the new workouts out of the steps.
                        try? await steps.sync()
                    }
                } else {
                    perform { try database.setHealthSync(since: nil) }
                }
            })
    }

    private var stepsBinding: Binding<Bool> {
        Binding(
            get: { settings.stepsSince != nil },
            set: { on in
                if on {
                    newGoalText = Self.goalString(settings.stepGoal)
                    askingForGoal = true
                } else {
                    perform { try database.setStepsSince(nil) }
                }
            })
    }

    /// Saves the goal, or none, and then asks for access. A goal that is refused
    /// leaves steps off.
    private func turnOnSteps() {
        let goal: Double?
        switch Self.typedGoal(newGoalText) {
        case .none: goal = nil
        case .value(let steps): goal = steps
        case .refused(let message):
            alert = AlertMessage(title: "Steps are still off", text: message)
            return
        }
        askHealth {
            try database.setStepGoal(goal)
            // Replaces a refused goal left in the field.
            goalMessage = nil
            goalText = SettingsView.fieldString(goal)
            try await steps.turnOn()
        }
    }

    /// Runs a request for access, then shows its error, if any.
    private func askHealth(_ request: @escaping () async throws -> Void) {
        Task {
            do {
                try await request()
            } catch {
                alert = AlertMessage(title: "Couldn't ask for access", error: error)
            }
            await checkAccess()
        }
    }

    private func checkAccess() async {
        needsAccess = (try? await health.needsAccess()) ?? false
        stepsNeedAccess = (try? await steps.needsAccess()) ?? false
    }

    /// Checks the same range as `setExercisePercent`, so a bad value shows
    /// in the footer rather than as an alert.
    private func savePercent() {
        let text = percentText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            percentMessage = nil
            perform { try database.setExercisePercent(nil) }
            return
        }
        guard let value = Format.parse(text), AppSettings.isValidExercisePercent(value) else {
            percentMessage = AppDatabaseError.exercisePercentOutOfRange.errorDescription
            return
        }
        percentMessage = nil
        perform { try database.setExercisePercent(value) }
        percentText = SettingsView.fieldString(value)
    }

    private func saveMax() {
        let text = maxText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            maxMessage = nil
            perform { try database.setExerciseMaxKcal(nil) }
            return
        }
        guard let value = Format.parse(text), AppSettings.isValidExerciseMax(value) else {
            maxMessage = AppDatabaseError.exerciseMaxNotPositive.errorDescription
            return
        }
        maxMessage = nil
        perform { try database.setExerciseMaxKcal(value) }
        maxText = SettingsView.fieldString(value)
    }

    /// An emptied field goes back to the default.
    private func saveBaseline() {
        let text = baselineText.trimmingCharacters(in: .whitespaces)
        let value = Format.parse(text)
        guard text.isEmpty || value.map(AppSettings.isValidStepBaseline) == true else {
            baselineMessage = AppDatabaseError.stepBaselineOutOfRange.errorDescription
            return
        }
        baselineMessage = nil
        perform { try database.setStepBaseline(value) }
        baselineText = SettingsView.fieldString(value ?? Double(StepMath.defaultBaseline))
    }

    private func saveGoal() {
        let goal: Double?
        switch Self.typedGoal(goalText) {
        case .none: goal = nil
        case .value(let steps): goal = steps
        case .refused(let message):
            goalMessage = message
            return
        }
        goalMessage = nil
        perform { try database.setStepGoal(goal) }
        goalText = SettingsView.fieldString(goal)
    }

    private static func goalString(_ goal: Int?) -> String {
        SettingsView.fieldString(goal.map(Double.init))
    }

    /// What the text in a step goal field means.
    static func typedGoal(_ text: String) -> SettingsView.TypedGoal {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return .none }
        guard let value = Format.parse(text), AppSettings.isValidStepGoal(value) else {
            return .refused(AppDatabaseError.stepGoalOutOfRange.localizedDescription)
        }
        return .value(value)
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
