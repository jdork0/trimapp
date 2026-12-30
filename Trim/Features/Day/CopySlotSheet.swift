import GRDBQuery
import SwiftUI

/// Copies entries and drinks of a slot on another day into this slot: all of
/// them, unless the user unticks some.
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

    private func copy(_ items: Set<SlotItemID>) {
        do {
            try database.copySlot(
                from: (LocalDate(containing: sourceDay), sourceSlot), to: (targetDate, targetSlot),
                only: items)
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

/// The source slot's entries and drinks, each with a tick, and the "Copy n
/// items" button, which copies the ticked ones.
private struct SlotPreviewSection: View {
    @Query<SlotPreviewRequest> private var preview: SlotPreview
    /// What the user unticked, on any day or slot shown so far. Another slot
    /// therefore starts fully ticked, and going back to one keeps its ticks.
    @State private var unticked: Set<SlotItemID> = []
    let isTarget: Bool
    let onCopy: (Set<SlotItemID>) -> Void

    init(date: LocalDate, slot: Slot, isTarget: Bool, onCopy: @escaping (Set<SlotItemID>) -> Void) {
        self.isTarget = isTarget
        self.onCopy = onCopy
        _preview = Query(constant: SlotPreviewRequest(date: date, slot: slot))
    }

    var body: some View {
        let all = preview.itemIDs
        let ticked = preview.excluding(unticked)
        let tickedIDs = ticked.itemIDs

        Section {
            if all.isEmpty {
                Text("Nothing logged").foregroundStyle(.secondary)
            }
            ForEach(preview.entries) { entry in
                row(entry.slotItemID, title: entry.name, kcal: entry.totals.kcal)
            }
            ForEach(preview.drinks) { drink in
                row(drink.slotItemID, title: drink.title, kcal: drink.kcal)
            }
        } header: {
            HStack {
                Text("Preview")
                Spacer()
                if all.count > 1 {
                    Group {
                        if tickedIDs == all {
                            Button("Deselect all") { unticked.formUnion(all) }
                        } else {
                            Button("Select all") { unticked.subtract(all) }
                        }
                    }
                    .buttonStyle(.borderless)
                    // iOS 17 and 18 capitalize a header; only its title should be.
                    .textCase(nil)
                }
            }
        } footer: {
            if !all.isEmpty {
                Text("\(Format.kcal(ticked.totalKcal)) kcal selected")
            }
        }

        Section {
            Button(tickedIDs.count == 1 ? "Copy 1 item" : "Copy \(tickedIDs.count) items") { onCopy(tickedIDs) }
                .disabled(tickedIDs.isEmpty || isTarget)
        } footer: {
            if isTarget {
                Text("Choose a different day or meal to copy from.")
            }
        }
    }

    private func row(_ id: SlotItemID, title: String, kcal: Double) -> some View {
        let isTicked = !unticked.contains(id)
        return Button {
            unticked.formSymmetricDifference([id])
        } label: {
            HStack {
                Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isTicked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                Text(title)
                Spacer()
                Text(Format.kcal(kcal)).monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(isTicked ? .isSelected : [])
    }
}
