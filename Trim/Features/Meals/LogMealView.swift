import GRDBQuery
import SwiftUI

/// The preview of a saved meal and its "Log n items" button, pushed from
/// AddFoodSheet, or shown by LogItemSheet with the day and meal pickers.
/// When an item no longer fits its food, the button is disabled and the
/// footer says which item to fix.
struct LogMealView: View {
    @Environment(\.appDatabase) private var database
    @Query<MealDetailRequest> private var detail: MealDetail?
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var alert: AlertMessage?

    let date: LocalDate
    let slot: Slot
    /// Nil when the day and meal were chosen before this screen opened.
    let targetPicker: LogTargetPicker?
    let onDone: () -> Void

    init(
        mealID: Int64, date: LocalDate, slot: Slot, targetPicker: LogTargetPicker? = nil,
        onDone: @escaping () -> Void
    ) {
        self.date = date
        self.slot = slot
        self.targetPicker = targetPicker
        self.onDone = onDone
        _detail = Query(constant: MealDetailRequest(mealID: mealID))
    }

    var body: some View {
        ThemedForm {
            if let detail {
                targetPicker
                Section {
                    if detail.items.isEmpty {
                        Text("This meal has no items.").foregroundStyle(.secondary)
                    }
                    ForEach(detail.items) { MealItemRow(item: $0) }
                } header: {
                    Text(detail.meal.name)
                } footer: {
                    if let empty = detail.items.first(where: \.isEmptyRecipe) {
                        Text(AppDatabaseError.recipeEmpty(name: empty.food.name).localizedDescription)
                    } else if let unavailable = detail.items.first(where: { !$0.isAvailable }) {
                        Text("\(unavailable.food.name): \(unavailable.amountText) no longer fits the saved food. Edit the item in Foods → Meals.")
                    } else if !detail.items.isEmpty {
                        Text("\(Format.kcal(detail.totalKcal)) kcal in total")
                    }
                }

                Section {
                    Button(logTitle(detail), action: { log(detail) })
                        .disabled(!detail.canLog)
                }
            } else {
                Text("This meal was deleted.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Add to \(slots.name(of: slot))")
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    private func logTitle(_ detail: MealDetail) -> String {
        detail.items.count == 1 ? "Log 1 item" : "Log \(detail.items.count) items"
    }

    private func log(_ detail: MealDetail) {
        do {
            try database.logMeal(id: detail.id, date: date, slot: slot)
            onDone()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
