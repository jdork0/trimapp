import GRDBQuery
import SwiftUI

/// Copies every entry and drink of a slot on another day into this slot.
struct CopySlotSheet: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var sourceDay: Date
    @State private var sourceSlot: Slot
    @State private var alert: AlertMessage?

    let targetDate: LocalDate
    let targetSlot: Slot

    /// The source defaults to the same slot on the day before.
    init(targetDate: LocalDate, targetSlot: Slot) {
        self.targetDate = targetDate
        self.targetSlot = targetSlot
        _sourceDay = State(initialValue: targetDate.adding(days: -1).noonDate)
        _sourceSlot = State(initialValue: targetSlot)
    }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section("Copy from") {
                    DatePicker("Day", selection: $sourceDay, displayedComponents: .date)
                    SourceSlotPicker(date: LocalDate(containing: sourceDay), selection: $sourceSlot)
                }
                SlotPreviewSection(
                    date: LocalDate(containing: sourceDay), slot: sourceSlot,
                    isTarget: LocalDate(containing: sourceDay) == targetDate && sourceSlot == targetSlot,
                    onCopy: copy)
            }
            .navigationTitle("Copy to \(slots.name(of: targetSlot))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        }
    }

    private func copy() {
        do {
            try database.copySlot(
                from: (LocalDate(containing: sourceDay), sourceSlot), to: (targetDate, targetSlot))
            dismiss()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

/// The source slot picker: the visible slots, plus hidden slots that have
/// entries or drinks on the source day, plus the current selection.
private struct SourceSlotPicker: View {
    @Query<DayRequest> private var day: DayData
    @Binding var selection: Slot

    init(date: LocalDate, selection: Binding<Slot>) {
        _day = Query(constant: DayRequest(date: date))
        _selection = selection
    }

    var body: some View {
        Picker("Meal", selection: $selection) {
            ForEach(choices) { Text($0.name).tag($0.slot) }
        }
    }

    private var choices: [MealSlot] {
        day.slots.copySourceChoices(used: day.usedSlots, selection: selection)
    }
}

/// The source slot's entries and drinks, and the "Copy n items" button.
private struct SlotPreviewSection: View {
    @Query<SlotPreviewRequest> private var preview: SlotPreview
    let isTarget: Bool
    let onCopy: () -> Void

    init(date: LocalDate, slot: Slot, isTarget: Bool, onCopy: @escaping () -> Void) {
        self.isTarget = isTarget
        self.onCopy = onCopy
        _preview = Query(constant: SlotPreviewRequest(date: date, slot: slot))
    }

    var body: some View {
        Section {
            if itemCount == 0 {
                Text("Nothing logged").foregroundStyle(.secondary)
            }
            ForEach(preview.entries) { entry in
                HStack {
                    Text(entry.name)
                    Spacer()
                    Text(Format.kcal(entry.totals.kcal)).monospacedDigit()
                }
            }
            ForEach(preview.drinks) { drink in
                HStack {
                    Text(drink.title)
                    Spacer()
                    Text(Format.kcal(drink.kcal)).monospacedDigit()
                }
            }
        } header: {
            Text("Preview")
        } footer: {
            if itemCount > 0 {
                Text("\(Format.kcal(preview.totalKcal)) kcal in total")
            }
        }

        Section {
            Button(copyTitle, action: onCopy)
                .disabled(itemCount == 0 || isTarget)
        } footer: {
            if isTarget {
                Text("Choose a different day or meal to copy from.")
            }
        }
    }

    /// Entries and drinks: what Copy copies.
    private var itemCount: Int {
        preview.entries.count + preview.drinks.count
    }

    private var copyTitle: String {
        itemCount == 1 ? "Copy 1 item" : "Copy \(itemCount) items"
    }
}
