import GRDBQuery
import SwiftUI

/// The day's exercise entries, with add, edit and swipe to delete. A workout
/// from Apple Health also shows the app that recorded it; one that doesn't
/// count, because it overlaps another, can be swiped to count instead. The
/// day's steps come first and can't be changed.
struct ExerciseSection: View {
    let entries: [ExerciseEntry]
    let steps: DaySteps?
    let stepKcal: Double
    let stepBaseline: Int
    let stepGoal: Int?
    /// From `DayData.uncountedWorkouts`.
    let uncounted: [String: String]
    let deleted: [DeletedWorkout]
    let mode: ExerciseMode
    /// Everything logged, and the part shown in the day summary. The header
    /// compares them when a limit makes them differ.
    let loggedKcal: Double
    let summaryKcal: Double
    let onAdd: () -> Void
    let onEdit: (ExerciseEntry) -> Void
    let onDelete: (ExerciseEntry) -> Void
    let onCount: (ExerciseEntry) -> Void
    let onRestore: (DeletedWorkout) -> Void

    var body: some View {
        Section {
            if let steps {
                stepsRow(steps)
                    .boxedRow(isFirst: true, isLast: false)
            }
            ForEach(entries) { entry in
                let overlapped = entry.healthUuid.flatMap { uncounted[$0] }
                Button { onEdit(entry) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.description)
                            if entry.isSynced {
                                syncedDetails(entry, overlapped: overlapped)
                            }
                        }
                        Spacer()
                        Text(Format.kcal(entry.kcal)).monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .foregroundStyle(overlapped == nil ? .primary : .secondary)
                .ownsHorizontalSwipe()
                .swipeActions {
                    Button("Delete", role: .destructive) { onDelete(entry) }
                    if overlapped != nil {
                        Button("Count this one") { onCount(entry) }.tint(.blue)
                    }
                }
                .boxedRow(isFirst: steps == nil && entry.id == entries.first?.id, isLast: false)
            }
            Button(action: onAdd) {
                Label("Add exercise", systemImage: "plus").lineArtAction()
            }
            .boxedRow(isFirst: steps == nil && entries.isEmpty, isLast: deleted.isEmpty)
            if !deleted.isEmpty {
                Menu {
                    ForEach(deleted) { workout in
                        Button(Self.title(of: workout)) { onRestore(workout) }
                    }
                } label: {
                    Label("Restore deleted workouts", systemImage: "arrow.uturn.backward")
                }
                .boxedRow(isFirst: false, isLast: true)
            }
        } header: {
            BoxedSectionHeader {
                Text("Exercise").fontWeight(.bold)
                if let line = Format.exerciseHeaderLine(logged: loggedKcal, counted: summaryKcal) {
                    Text(line)
                        .font(.caption)
                        .monospacedDigit()
                }
            }
        } footer: {
            if mode == .trackedOnly {
                Text("Exercise is tracked only; it doesn't add to the budget.")
            }
        }
    }

    /// "HIIT, 6:00 PM, Fitness".
    private static func title(of workout: DeletedWorkout) -> String {
        let start = Date(timeIntervalSince1970: workout.startAt).formatted(date: .omitted, time: .shortened)
        return "\(workout.description), \(start), \(workout.sourceName)"
    }

    private func stepsRow(_ steps: DaySteps) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.stepsTitle(steps.steps, goal: stepGoal))
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill").accessibilityLabel("From Apple Health")
                    Text(Format.stepsNote(
                        steps, baseline: stepBaseline, kcal: stepKcal, hasTyped: entries.contains { !$0.isSynced }))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Format.kcal(stepKcal)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func syncedDetails(_ entry: ExerciseEntry, overlapped: String?) -> some View {
        Group {
            // Not a Label: a list gives its icon a wide column.
            HStack(spacing: 4) {
                Image(systemName: "heart.fill").accessibilityLabel("From Apple Health")
                Text(entry.sourceName ?? "Apple Health")
            }
            if let overlapped {
                Text("Not counted: overlaps \(overlapped)")
            }
            if entry.kcal == 0 {
                Text("No calories. Tap to enter them.")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Adds or edits one exercise entry. "Other" is a freeform description
/// and kcal. "Run" and "Walk" take a distance in km, fill in active kcal from
/// `ExerciseMath` and the tracked weight (still editable) and save a
/// description such as "Run (5km)". Only the description and kcal are stored,
/// so editing a saved entry opens on "Other".
struct ExerciseFormSheet: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Query<ExerciseWeightRequest> private var weight: WeightPoint?
    @State private var kind: ExerciseKind = .other
    @State private var description: String
    @State private var distanceText = ""
    @State private var kcalText: String
    @State private var alert: AlertMessage?

    let date: LocalDate
    let entry: ExerciseEntry?

    init(date: LocalDate, entry: ExerciseEntry?) {
        self.date = date
        self.entry = entry
        _weight = Query(constant: ExerciseWeightRequest(date: date))
        _description = State(initialValue: entry?.description ?? "")
        _kcalText = State(initialValue: entry.map { Self.isWithoutCalories($0) ? "" : Format.kcal($0.kcal) } ?? "")
    }

    /// A workout from Apple Health that came without calories. Its field
    /// starts empty, and it can be saved that way.
    private static func isWithoutCalories(_ entry: ExerciseEntry) -> Bool {
        entry.isSynced && entry.kcal == 0
    }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(ExerciseKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if kind == .other {
                        TextField("Description, such as “30 min walk”", text: $description)
                    } else {
                        HStack {
                            TextField("Distance", text: $distanceText)
                                .keyboardType(.decimalPad)
                            Text("km").foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        TextField(kind == .other ? "Calories" : "Active calories", text: $kcalText)
                            .keyboardType(.numberPad)
                        Text("kcal").foregroundStyle(.secondary)
                    }
                } footer: {
                    if kind != .other {
                        Text(Self.estimateNote(weight: weight))
                    }
                }
            }
            .navigationTitle(entry == nil ? "Add exercise" : "Edit exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(savedDescription == nil || (kcal == nil && !keepsCalories))
                }
            }
            // Under Run or Walk, a new kind or distance replaces the kcal
            // with the estimate, overwriting a manual edit; an invalid
            // distance empties it. Switching to Other changes nothing.
            .onChange(of: kind) { _, _ in fillEstimate() }
            .onChange(of: distanceText) { _, _ in fillEstimate() }
            // A sync can bring a new weight while the sheet is open.
            .onChange(of: weight) { old, new in
                kcalText = Self.kcalText(kcalText, kind: kind, distanceKm: distanceKm, from: old, to: new)
            }
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        }
        .presentationDetents([.medium])
    }

    /// The distance when it is a number above 0.
    private var distanceKm: Double? {
        guard let value = Format.parse(distanceText), value > 0 else { return nil }
        return value
    }

    /// The description to save: the typed one under Other, or "Run (5km)"
    /// under Run and Walk. Nil when Save should stay off.
    private var savedDescription: String? {
        if kind == .other {
            let typed = description.trimmed
            return typed.isEmpty ? nil : typed
        }
        guard let distanceKm else { return nil }
        // Up to 3 decimals, so the description shows the distance the
        // estimate used: 5.25 km stays "5.25".
        return "\(kind.title) (\(Format.editable(distanceKm))km)"
    }

    private var kcal: Double? {
        guard let value = Format.parse(kcalText), value > 0 else { return nil }
        return value
    }

    /// True when a workout that came without calories is saved with the field
    /// left empty: a sync may have filled them in while this sheet was open.
    private var keepsCalories: Bool {
        guard let entry else { return false }
        return Self.isWithoutCalories(entry) && kcalText.trimmed.isEmpty
    }

    private func fillEstimate() {
        guard kind != .other else { return }
        kcalText = Self.estimateText(kind: kind, distanceKm: distanceKm, weight: weight)
    }

    /// A whole number without grouping, so the field reads "2616", not
    /// "2,616". Empty without a valid distance. An estimate that rounds to 0
    /// leaves Save off.
    private static func estimateText(kind: ExerciseKind, distanceKm: Double?, weight: WeightPoint?) -> String {
        distanceKm
            .flatMap { ExerciseMath.activeKcal(kind: kind, distanceKm: $0, weightKg: weight?.value) }
            .map { Format.editable($0.rounded()) } ?? ""
    }

    /// The calories field after the weight changes from `old` to `new`: the new
    /// estimate, unless `text` was typed over the old one or under Other.
    static func kcalText(
        _ text: String, kind: ExerciseKind, distanceKm: Double?, from old: WeightPoint?, to new: WeightPoint?
    ) -> String {
        guard kind != .other, text == estimateText(kind: kind, distanceKm: distanceKm, weight: old) else { return text }
        return estimateText(kind: kind, distanceKm: distanceKm, weight: new)
    }

    /// What the estimate counts, and the weight it uses.
    static func estimateNote(weight: WeightPoint?, locale: Locale = .current) -> String {
        let used = weight.map { "your weight of \(Format.weight($0.value, locale: locale))" }
            ?? "a typical weight of \(Format.editable(ExerciseMath.defaultWeightKg)) kg"
        return "Estimated from the distance and \(used). Active calories leave out what you'd burn at rest."
    }

    private func save() {
        guard let description = savedDescription, kcal != nil || keepsCalories else { return }
        do {
            if let entry {
                try database.updateExercise(entry, description: description, kcal: kcal)
            } else if let kcal {
                try database.addExercise(date: date, description: description, kcal: kcal)
            }
            dismiss()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
