import GRDBQuery
import SwiftUI

/// Settings → Meal slots: rename a slot in place, drag to reorder (in edit
/// mode), swipe to remove, + to add, and restore a removed slot. Removing a
/// slot that has entries, drinks or everyday foods hides it instead of
/// deleting it (`removeSlot`). Swiping a removed slot deletes it and all of
/// those, after a warning
/// (`deleteRemovedSlot`).
struct MealSlotsView: View {
    @Environment(\.appDatabase) private var database
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var isAdding = false
    @State private var newName = ""
    @State private var alert: AlertMessage?
    /// The removed slot waiting for the delete warning to be answered.
    @State private var pendingDelete: (slot: MealSlot, usage: AppDatabase.SlotUsage)?

    var body: some View {
        ThemedList {
            Section {
                ForEach(slots.visible) { slot in
                    SlotNameField(slot: slot, onRename: rename)
                        .deleteDisabled(slots.visible.count == 1)
                }
                .onMove(perform: move)
                .onDelete(perform: remove)
            } footer: {
                Text("Renaming a meal slot renames it on past days too. Removing one that has entries, drinks or everyday foods keeps them: the slot still shows on the days it has entries or drinks, and can be restored below. Swipe a removed slot to delete it and everything in it.")
            }
            if !slots.hidden.isEmpty {
                Section("Removed") {
                    ForEach(slots.hidden) { slot in
                        HStack {
                            Text(slot.name)
                            Spacer()
                            Button("Restore") { perform { try database.restoreSlot(slot.slot) } }
                                .buttonStyle(.borderless)
                        }
                    }
                    .onDelete(perform: askToDelete)
                }
            }
        }
        .navigationTitle("Meal slots")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EditButton()
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    newName = ""
                    isAdding = true
                } label: {
                    Image(systemName: "plus").accessibilityLabel("Add meal slot")
                }
            }
        }
        .alert("New meal slot", isPresented: $isAdding) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Add") { perform { try database.addSlot(name: newName) } }
        }
        // On the List, not in the Removed section, so it outlives that
        // section when the last removed slot is deleted. `presenting` hands
        // the slot to the button, since dismissing may clear
        // `pendingDelete` before the button's action runs.
        .confirmationDialog(
            pendingDelete.map { Format.deleteSlotWarning(name: $0.slot.name, usage: $0.usage) } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { pending in
            Button("Delete", role: .destructive) {
                perform { try database.deleteRemovedSlot(pending.slot.slot) }
                pendingDelete = nil
            }
        }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    /// Reads the swiped slot's usage and shows the warning. The row stays
    /// until the user taps Delete. One row is swiped at a time, so only the
    /// first offset is used.
    private func askToDelete(at offsets: IndexSet) {
        guard let index = offsets.first else { return }
        let slot = slots.hidden[index]
        perform { pendingDelete = (slot, try database.slotUsage(slot.slot)) }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var order = slots.visible.map(\.slot)
        order.move(fromOffsets: source, toOffset: destination)
        perform { try database.reorderSlots(order) }
    }

    private func remove(at offsets: IndexSet) {
        let targets = offsets.map { slots.visible[$0].slot }
        perform {
            for target in targets {
                try database.removeSlot(target)
            }
        }
    }

    /// Returns false, after showing the error, when the name was refused.
    private func rename(_ slot: MealSlot, to name: String) -> Bool {
        do {
            try database.renameSlot(slot.slot, name: name)
            return true
        } catch {
            alert = AlertMessage(error: error)
            return false
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

/// A slot's name, edited in place. It saves on Return or when it loses
/// focus. A refused name puts back the stored one.
private struct SlotNameField: View {
    let slot: MealSlot
    let onRename: (MealSlot, String) -> Bool
    @State private var text: String
    @FocusState private var focused: Bool

    init(slot: MealSlot, onRename: @escaping (MealSlot, String) -> Bool) {
        self.slot = slot
        self.onRename = onRename
        _text = State(initialValue: slot.name)
    }

    var body: some View {
        TextField("Name", text: $text)
            .focused($focused)
            .submitLabel(.done)
            .onSubmit(save)
            .onChange(of: focused) { _, isFocused in
                if !isFocused { save() }
            }
            .onChange(of: slot.name) { _, name in
                if !focused { text = name }
            }
    }

    private func save() {
        guard text != slot.name else { return }
        if onRename(slot, text) {
            text = text.trimmed
        } else {
            text = slot.name
        }
    }
}
