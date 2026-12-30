import SwiftUI

/// One meal slot on the Day screen: its entries, then its drinks, kcal and
/// macro subtotals (drinks included), Add button and a menu with "Copy from
/// another day…", "Add drink…" (with alcohol tracking on), "Save as meal…",
/// "Save as everyday meal" and, with nutrient tracking on, "Nutrients".
/// Long-pressing an entry offers "Move to" another visible slot; a drink
/// changes slot in its form instead.
///
/// A hidden slot takes no new entries or drinks: it has no Add button, no
/// "Copy from another day…", no "Add drink…" and no "Save as everyday meal". Its entries can still be
/// edited, moved out, deleted and saved as a meal, and its drinks edited
/// and deleted.
///
/// In the line-art theme a box is drawn round the rows, the Add button
/// included.
struct SlotSection: View {
    let title: String
    let isHidden: Bool
    let entries: [LogEntry]
    /// The drinks in this slot.
    let drinks: [DrinkEntry]
    /// The visible slots other than this one.
    let moveTargets: [MealSlot]
    let onAdd: () -> Void
    let onEdit: (LogEntry) -> Void
    let onDelete: (LogEntry) -> Void
    let onMove: (LogEntry, Slot) -> Void
    let onCopy: () -> Void
    /// Nil hides "Nutrients" (nutrient tracking off).
    let onNutrients: (() -> Void)?
    let onSaveAsMeal: () -> Void
    /// Nil hides "Save as everyday meal" (a hidden slot).
    let onSaveAsEveryday: (() -> Void)?
    let onEditDrink: (DrinkEntry) -> Void
    let onDeleteDrink: (DrinkEntry) -> Void
    /// Nil hides "Add drink…" (alcohol tracking off, or a hidden slot).
    let onAddDrink: (() -> Void)?

    var body: some View {
        Section {
            ForEach(entries) { entry in
                Button { onEdit(entry) } label: {
                    EntryRow(entry: entry)
                }
                .foregroundStyle(.primary)
                .ownsHorizontalSwipe()
                .swipeActions {
                    Button("Delete", role: .destructive) { onDelete(entry) }
                }
                .contextMenu {
                    if !moveTargets.isEmpty {
                        Menu {
                            ForEach(moveTargets) { target in
                                Button(target.name) { onMove(entry, target.slot) }
                            }
                        } label: {
                            Label("Move to", systemImage: "arrow.up.arrow.down")
                        }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { onDelete(entry) }
                }
                .boxedRow(
                    isFirst: entry.id == entries.first?.id,
                    isLast: isHidden && drinks.isEmpty && entry.id == entries.last?.id)
            }
            ForEach(drinks) { drink in
                Button { onEditDrink(drink) } label: {
                    DrinkRow(drink: drink)
                }
                .foregroundStyle(.primary)
                .ownsHorizontalSwipe()
                .swipeActions {
                    Button("Delete", role: .destructive) { onDeleteDrink(drink) }
                }
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) { onDeleteDrink(drink) }
                }
                .boxedRow(
                    isFirst: entries.isEmpty && drink.id == drinks.first?.id,
                    isLast: isHidden && drink.id == drinks.last?.id)
            }
            if !isHidden {
                Button(action: onAdd) {
                    Label("Add", systemImage: "plus").lineArtAction()
                }
                .boxedRow(isFirst: !hasItems, isLast: true)
            }
        } header: {
            BoxedSectionHeader {
                HStack {
                    Text(title).fontWeight(.bold)
                    Spacer()
                    if hasItems {
                        Text("\(Format.kcal(subtotal.foodKcal)) kcal")
                    }
                    Menu {
                        if !isHidden {
                            Button("Copy from another day…", action: onCopy)
                        }
                        if let onAddDrink {
                            Button("Add drink…", action: onAddDrink)
                        }
                        Button("Save as meal…", action: onSaveAsMeal)
                            .disabled(entries.isEmpty)
                        if let onSaveAsEveryday {
                            Button("Save as everyday meal", action: onSaveAsEveryday)
                                .disabled(entries.isEmpty)
                        }
                        if let onNutrients, hasItems {
                            Button("Nutrients", action: onNutrients)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            // Not the heading's ink: it can be tapped.
                            .foregroundStyle(.tint)
                            .accessibilityLabel("\(title) options")
                    }
                }
                if hasItems {
                    Text(macroLine)
                        .font(.caption)
                        .monospacedDigit()
                }
            }
        }
    }

    private var hasItems: Bool {
        !entries.isEmpty || !drinks.isEmpty
    }

    private var subtotal: DayTotals {
        DayTotals.compute(entries: entries, exercise: [], drinks: drinks)
    }

    /// "Protein 20 g · Fat 9 g · Carbs 31 g", rounded to whole grams like
    /// the day summary.
    private var macroLine: String {
        let totals = subtotal
        return Format.macroLine(protein: totals.protein, fat: totals.fat, carbs: totals.carbs)
    }
}

private struct EntryRow: View {
    let entry: LogEntry

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                if entry.kind == .food {
                    Text([entry.brand, Format.amount(of: entry)].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Format.kcal(entry.totals.kcal))
                .monospacedDigit()
        }
        .contentShape(Rectangle())
    }
}
