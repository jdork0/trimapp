import GRDBQuery
import SwiftUI

/// Shown in place of the tabs on a new install and after a factory reset, so
/// that nobody misses a feature that is off by default. The switches and the
/// goal are the ones in Settings, and save as they change there. In the line-art
/// theme, the place setting from Day has the greeting on its plate.
struct WelcomeView: View {
    @Environment(\.appDatabase) private var database
    @Query(SettingsRequest()) private var settings: AppSettings
    @AppStorage(Welcome.pendingKey) private var pending = false
    @Environment(\.lineArt) private var lineArt
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The rim is drawn from the fork round the plate as the screen opens.
    @State private var isPlateDrawn = false

    @State private var goalText = ""
    @State private var goalMessage: String?
    @FocusState private var goalFocused: Bool
    @State private var alert: AlertMessage?

    /// Not at the largest text sizes, as on Day.
    private var showsPlate: Bool { lineArt && !textSize.isAccessibilitySize }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    if showsPlate {
                        plate.listRowSeparator(.hidden)
                    }
                    // Kept short, so that the last switch shows above Continue.
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Track what matters to you. Trim the rest.")
                            .font(.headline)
                        Text("Trim can be a basic calorie counter, or also follow your exercise, weight goals, nutrients and alcohol.")
                        Text("No accounts, online sync or AI suggestions. Your data stays with you.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    goalRow
                } footer: {
                    if let goalMessage {
                        Text(goalMessage).foregroundStyle(.red)
                    }
                }
                trackingSection
            }
            .scrollDismissesKeyboard(.immediately)
            .safeAreaInset(edge: .bottom) { continueButton }
            // On the plate instead, when it shows.
            .navigationTitle(showsPlate ? "" : "Welcome to Trim")
            .navigationBarTitleDisplayMode(showsPlate ? .inline : .large)
            .toolbar {
                // Not in `.keyboard`, as in `SettingsView`.
                if goalFocused {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { goalFocused = false }
                    }
                }
            }
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
            .onAppear { goalText = SettingsView.fieldString(settings.goalKcal) }
            .onChange(of: goalFocused) { _, isFocused in
                if !isFocused { saveGoal() }
            }
        }
    }

    // MARK: Sections

    private var plate: some View {
        PlateGauge(progress: isPlateDrawn || reduceMotion ? 1 : 0) {
            VStack(spacing: 0) {
                Text("Welcome to").font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
                Text("Trim").font(.system(size: 30, weight: .light, design: .rounded))
            }
            .accessibilityElement()
            .accessibilityLabel("Welcome to Trim")
            .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .onAppear { isPlateDrawn = true }
    }

    private var goalRow: some View {
        HStack {
            Text("Daily goal")
            TextField("Optional", text: $goalText)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($goalFocused)
            Text("kcal").foregroundStyle(.secondary)
        }
    }

    private var trackingSection: some View {
        Section {
            tracker(
                "Exercise", "Log workouts and add them to your budget.",
                isOn: settings.exerciseMode != .off
            ) { try database.setExerciseMode($0 ? .addsToBudget : .off) }
            tracker(
                "Weight", "Charts, a goal weight and a suggested goal.",
                isOn: settings.weightEnabled, set: database.setWeightEnabled)
            tracker(
                "Nutrients", "See fibre, sodium, vitamins and more.",
                isOn: settings.nutrientsEnabled, set: database.setNutrientsEnabled)
            tracker(
                "Alcohol", "Log drinks, with standard drinks and estimated calories.",
                isOn: settings.alcoholEnabled, set: database.setAlcoholEnabled)
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tracking")
                LineArtRule()
            }
            .lineArtHeader()
        } footer: {
            Text("You can change all of this in Settings, where you'll also find goal weight, Apple Health sync, meal names and themes.")
        }
    }

    private func tracker(
        _ title: String, _ detail: String, isOn: Bool, set: @escaping (Bool) throws -> Void
    ) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { on in perform { try set(on) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    /// Below the form rather than in it, so that it is always in view.
    private var continueButton: some View {
        Button {
            if saveGoal() {
                pending = false
            } else if let goalMessage {
                // The message under the field can be scrolled out of view.
                alert = AlertMessage(title: "Check your daily goal", text: goalMessage)
            }
        } label: {
            Text("Continue").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .lineArtFilledLabel()
        .padding()
        .background(.bar)
    }

    // MARK: Saving

    /// False when the goal was refused or couldn't be saved.
    @discardableResult
    private func saveGoal() -> Bool {
        let goal: Double?
        switch SettingsView.typedGoal(goalText) {
        case .none: goal = nil
        case .value(let value): goal = value
        case .refused(let message):
            goalMessage = message
            return false
        }
        goalMessage = nil
        guard perform({ try database.setGoal(goal) }) else { return false }
        goalText = SettingsView.fieldString(goal)
        return true
    }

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
}
