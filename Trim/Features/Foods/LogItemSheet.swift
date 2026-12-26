import GRDBQuery
import SwiftUI

/// Logs a food, meal or recipe opened in the Foods tab. The tab has no day or
/// meal of its own, so the logging screen also shows pickers for both. They
/// start at today and the usual meal for the time of day
/// (`MealSlots.suggested(hour:)`).
struct LogItemSheet: View {
    enum Item {
        /// A saved food, or a recipe's linked food.
        case food(id: Int64)
        case meal(id: Int64)
    }

    @Environment(\.dismiss) private var dismiss
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var day: Date
    /// Set from the user's slots once they're read. Not in `init`: there the
    /// environment still holds the preview database, not the real one.
    @State private var slot: Slot?

    let item: Item

    init(item: Item, today: LocalDate) {
        self.item = item
        _day = State(initialValue: today.noonDate)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let slot {
                    content(slot: slot)
                } else {
                    ProgressView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .onAppear(perform: suggestSlot)
        .onChange(of: slots) { suggestSlot() }
    }

    private func suggestSlot() {
        guard slot == nil else { return }
        slot = slots.suggested(hour: Calendar.current.component(.hour, from: .now))
    }

    @ViewBuilder
    private func content(slot: Slot) -> some View {
        let date = LocalDate(containing: day)
        let picker = LogTargetPicker(
            day: $day, slot: Binding(get: { slot }, set: { self.slot = $0 }))
        switch item {
        case .food(let id):
            AmountSheet(
                mode: .logSaved(foodID: id, destination: .log(date, slot)), onDone: { dismiss() },
                targetPicker: picker)
        case .meal(let id):
            LogMealView(mealID: id, date: date, slot: slot, targetPicker: picker, onDone: { dismiss() })
        }
    }
}

/// The day and meal to log to, as a form section.
struct LogTargetPicker: View {
    @Binding var day: Date
    @Binding var slot: Slot

    var body: some View {
        Section {
            DatePicker("Day", selection: $day, displayedComponents: .date)
            MealPicker(slot: $slot)
        }
    }
}
