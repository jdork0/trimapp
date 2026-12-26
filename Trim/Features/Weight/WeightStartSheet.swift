import SwiftUI

/// Sets, moves or removes the date the change is measured from.
struct WeightStartSheet: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var alert: AlertMessage?

    /// Nil when there is none yet.
    let start: LocalDate?
    let today: LocalDate

    init(start: LocalDate?, today: LocalDate) {
        self.start = start
        self.today = today
        // After flying west, a date set before can be tomorrow.
        _date = State(initialValue: min(start ?? today, today).noonDate)
    }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    DatePicker("Starting date", selection: $date, in: ...today.noonDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                } footer: {
                    Text("The change is measured from the closest day with a reading. Moving this date doesn't delete anything.")
                }
                if start != nil {
                    Section {
                        Button("Remove starting date", role: .destructive) { save(nil) }
                    }
                }
            }
            .navigationTitle("Starting date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(LocalDate(containing: date)) }
                }
            }
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        }
    }

    private func save(_ start: LocalDate?) {
        do {
            try database.setWeightStart(start)
            dismiss()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
