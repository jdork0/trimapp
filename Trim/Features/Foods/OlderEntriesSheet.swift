import GRDBQuery
import SwiftUI

/// A saved food's past entries whose values differ from the food's, each
/// with "Use current values", plus "Apply to all". Amounts never change.
struct OlderEntriesSheet: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Query<OlderEntriesRequest> private var older: OlderEntries?
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var isConfirmingAll = false
    @State private var alert: AlertMessage?

    init(foodID: Int64) {
        _older = Query(constant: OlderEntriesRequest(foodID: foodID))
    }

    var body: some View {
        NavigationStack {
            ThemedList {
                if let older {
                    ForEach(older.entries) { entry in
                        row(entry, food: older.food)
                    }
                }
            }
            .navigationTitle("Older values")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Apply to all") { isConfirmingAll = true }
                        .disabled(older?.entries.isEmpty ?? true)
                }
            }
            .confirmationDialog(
                "Replace the values in \(older?.entries.count ?? 0) entries? Amounts stay the same.",
                isPresented: $isConfirmingAll,
                titleVisibility: .visible
            ) {
                Button("Replace values", action: applyToAll)
            }
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
            // The sheet closes once every entry uses the current values.
            .onChange(of: older?.entries.isEmpty) { _, isEmpty in
                if isEmpty == true {
                    dismiss()
                }
            }
        }
    }

    private func row(_ entry: LogEntry, food: Food) -> some View {
        let factor = AmountMath.factor(unit: entry.amountUnit, quantity: entry.quantity, basis: entry.basis)
        let current = food.nutrients.scaled(by: factor).kcal
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(entry.date.displayString()) · \(slots.name(of: entry.slot))")
                Spacer()
                Text(Format.amount(of: entry)).foregroundStyle(.secondary)
            }
            HStack {
                // Rounded kcal can match when only a macro or another
                // nutrient changed.
                Group {
                    if Format.kcal(entry.totals.kcal) == Format.kcal(current) {
                        Text("Other nutrients changed")
                    } else {
                        Text("\(Format.kcal(entry.totals.kcal)) kcal → \(Format.kcal(current)) kcal")
                    }
                }
                .monospacedDigit()
                Spacer()
                Button("Use current values") { apply([entry.id!]) }
                    .buttonStyle(.borderless)
            }
            .font(.subheadline)
        }
    }

    private func applyToAll() {
        apply(older?.entries.compactMap(\.id) ?? [])
    }

    private func apply(_ ids: [Int64]) {
        do {
            try database.applyCurrentFoodValues(entryIDs: ids)
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}

/// The edit form's rows about past entries: "N past entries use older
/// values", which opens `OlderEntriesSheet`, and the count of entries with
/// a different measure.
struct OlderEntriesRows: View {
    @Query<OlderEntriesRequest> private var older: OlderEntries?
    @State private var showSheet = false
    private let foodID: Int64

    init(foodID: Int64) {
        self.foodID = foodID
        _older = Query(constant: OlderEntriesRequest(foodID: foodID))
    }

    var body: some View {
        if let older, !older.entries.isEmpty || older.differentBasisCount > 0 {
            Section {
                if !older.entries.isEmpty {
                    Button(Self.olderText(older.entries.count)) { showSheet = true }
                }
                if older.differentBasisCount > 0 {
                    Text(Self.differentText(older.differentBasisCount))
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showSheet) {
                OlderEntriesSheet(foodID: foodID)
            }
        }
    }

    private static func olderText(_ count: Int) -> String {
        count == 1 ? "1 past entry uses older values" : "\(count) past entries use older values"
    }

    private static func differentText(_ count: Int) -> String {
        count == 1
            ? "1 entry uses a different measure and can't be updated"
            : "\(count) entries use a different measure and can't be updated"
    }
}
