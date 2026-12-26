import GRDBQuery
import SwiftUI

/// One calorie field, used both to add a quick add and to edit one.
struct QuickAddSheet: View {
    enum Mode {
        case add(date: LocalDate, slot: Slot)
        case edit(entryID: Int64, kcal: Double, slot: Slot)
    }

    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var text: String
    @State private var slot: Slot
    @State private var alert: AlertMessage?
    @FocusState private var focused: Bool

    let mode: Mode
    /// Called after a save. From AddFoodSheet it closes the whole flow.
    let onSaved: () -> Void

    init(mode: Mode, onSaved: @escaping () -> Void) {
        self.mode = mode
        self.onSaved = onSaved
        switch mode {
        case .add(_, let slot):
            _text = State(initialValue: "")
            _slot = State(initialValue: slot)
        case .edit(_, let kcal, let slot):
            _text = State(initialValue: Format.kcal(kcal))
            _slot = State(initialValue: slot)
        }
    }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    HStack {
                        TextField("Calories", text: $text)
                            .keyboardType(.numberPad)
                            .focused($focused)
                            .font(.title3)
                        Text("kcal").foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Logged as calories only; protein, fat and carbs count as 0")
                }
                if case .edit = mode {
                    Section {
                        MealPicker(slot: $slot)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(kcal == nil)
                }
            }
            .onAppear { focused = true }
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        }
        .presentationDetents([.medium])
    }

    private var title: String {
        switch mode {
        case .add(_, let slot): "Quick add to \(slots.name(of: slot))"
        case .edit: "Edit quick add"
        }
    }

    /// The typed value when it is above 0.
    private var kcal: Double? {
        guard let value = Format.parse(text), value > 0 else { return nil }
        return value
    }

    private func save() {
        guard let kcal else { return }
        do {
            switch mode {
            case .add(let date, let slot):
                try database.quickAdd(kcal: kcal, date: date, slot: slot)
            case .edit(let entryID, _, _):
                try database.updateQuickAdd(id: entryID, kcal: kcal, slot: slot)
            }
            onSaved()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

/// Picks the meal an entry belongs to, in the edit sheets. It lists the
/// visible slots, plus the entry's own slot when it is hidden, so editing
/// an entry in a hidden slot keeps a valid selection, and the hidden slot
/// can be picked again after a mistaken tap.
struct MealPicker: View {
    @Binding var slot: Slot
    @Query(MealSlotsRequest()) private var slots: MealSlots
    /// The slot when the picker first appeared.
    @State private var original: Slot?

    var body: some View {
        Picker("Meal", selection: $slot) {
            ForEach(slots.pickerChoices(keeping: original ?? slot)) { choice in
                Text(choice.name).tag(choice.slot)
            }
        }
        .onAppear {
            if original == nil { original = slot }
        }
    }
}
