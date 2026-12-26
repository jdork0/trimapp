import SwiftUI

/// Adds or edits a typed weigh-in. When editing, the time is in the UTC offset
/// it was added in, so correcting a weight while travelling doesn't move it.
struct WeightFormSheet: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @State private var weightText: String
    @State private var bodyFatText: String
    @State private var takenAt: Date
    @State private var alert: AlertMessage?
    @FocusState private var weightFocused: Bool

    /// Nil when adding.
    let weighIn: WeighIn?
    let showsBodyFat: Bool

    init(weighIn: WeighIn?, showsBodyFat: Bool) {
        self.weighIn = weighIn
        self.showsBodyFat = showsBodyFat
        // Up to 3 decimals, so saving an unchanged 82.45 doesn't change it.
        _weightText = State(initialValue: weighIn?.weight.map { Format.editable($0.value) } ?? "")
        _bodyFatText = State(initialValue: weighIn?.bodyFat.map { Format.editable($0.value) } ?? "")
        _takenAt = State(initialValue: weighIn.map { Date(timeIntervalSince1970: $0.takenAt) } ?? .now)
    }

    var body: some View {
        NavigationStack {
            ThemedForm {
                HStack {
                    TextField("Weight", text: $weightText)
                        .keyboardType(.decimalPad)
                        .focused($weightFocused)
                        .accessibilityLabel("Weight")
                    Text("kg").foregroundStyle(.secondary)
                }
                if showsBodyFat {
                    HStack {
                        TextField("Body fat (optional)", text: $bodyFatText)
                            .keyboardType(.decimalPad)
                            .accessibilityLabel("Body fat")
                        Text("%").foregroundStyle(.secondary)
                    }
                }
                DatePicker("Time", selection: $takenAt, in: ...Date.now)
                    .environment(\.timeZone, timeZone)
            }
            .navigationTitle(weighIn == nil ? "Add reading" : "Edit reading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(weight == nil || bodyFat == nil)
                }
            }
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
            .onAppear { weightFocused = weighIn == nil }
        }
        .presentationDetents([.medium, .large])
    }

    private var timeZone: TimeZone {
        weighIn.flatMap { TimeZone(secondsFromGMT: $0.utcOffset) } ?? .current
    }

    private var weight: Double? { Format.parse(weightText) }

    /// What saving does to the body fat. Nil while its text isn't a number,
    /// which keeps Save off: taken as empty, "21.." would delete a typed value.
    private var bodyFat: AppDatabase.BodyFatEdit? {
        guard showsBodyFat else { return .keep }
        guard !bodyFatText.trimmed.isEmpty else { return .remove }
        return Format.parse(bodyFatText).map { .set($0) }
    }

    private func save() {
        guard let weight, let bodyFat else { return }
        do {
            if let weighIn {
                try database.updateWeighIn(weighIn, weight: weight, bodyFat: bodyFat, takenAt: takenAt)
            } else {
                let value: Double? = if case .set(let value) = bodyFat { value } else { nil }
                try database.addWeighIn(weight: weight, bodyFat: value, takenAt: takenAt)
            }
            dismiss()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
