import GRDBQuery
import SwiftUI

/// The day's drinks with no meal slot, shown like a meal: tap to edit,
/// swipe to delete, and an Add button. The header's kcal and carbs are for
/// the drinks listed here; its standard drinks are for every drink of the
/// day, slots included, since nothing else on the Day screen shows them.
struct AlcoholSection: View {
    /// The drinks with no slot.
    let drinks: [DrinkEntry]
    /// Every drink of the day, slots included.
    let dayStandardDrinks: Double
    let onAdd: () -> Void
    let onEdit: (DrinkEntry) -> Void
    let onDelete: (DrinkEntry) -> Void

    var body: some View {
        Section {
            ForEach(drinks) { drink in
                Button { onEdit(drink) } label: {
                    DrinkRow(drink: drink)
                }
                .foregroundStyle(.primary)
                .ownsHorizontalSwipe()
                .swipeActions {
                    Button("Delete", role: .destructive) { onDelete(drink) }
                }
                .boxedRow(isFirst: drink.id == drinks.first?.id, isLast: false)
            }
            Button(action: onAdd) {
                Label("Add", systemImage: "plus").lineArtAction()
            }
            .boxedRow(isFirst: drinks.isEmpty, isLast: true)
        } header: {
            BoxedSectionHeader {
                HStack {
                    Text("Alcohol").fontWeight(.bold)
                    Spacer()
                    if !drinks.isEmpty {
                        Text("\(Format.kcal(totals.foodKcal)) kcal")
                    }
                }
                if let line = Format.alcoholHeaderLine(
                    dayStandardDrinks: dayStandardDrinks, listedCarbs: totals.carbs, listsDrinks: !drinks.isEmpty
                ) {
                    Text(line)
                        .font(.caption)
                        .monospacedDigit()
                }
            }
        }
    }

    private var totals: DayTotals {
        DayTotals.compute(entries: [], exercise: [], drinks: drinks)
    }
}

/// One drink: title, amount and ABV, and kcal. Used by the Alcohol section
/// and the slot sections.
struct DrinkRow: View {
    let drink: DrinkEntry

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(drink.title)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Format.kcal(drink.kcal))
                .monospacedDigit()
        }
        .contentShape(Rectangle())
    }

    /// "2 × 341 mL · 5%", or "341 mL · 5%" for one drink.
    private var detail: String {
        let volume = "\(Format.decimal(drink.volumeMl)) mL"
        let amount = drink.count == 1 ? volume : "\(drink.count) × \(volume)"
        return "\(amount) · \(Format.decimal(drink.abv))%"
    }
}

/// Adds or edits one drink. Choosing a type fills in its standard volume
/// and first sub-type; choosing a sub-type fills in its usual ABV. A custom
/// drink has neither: its volume, ABV and calories are typed. The Meal
/// picker puts the drink in a slot, or in the Alcohol section (None).
struct DrinkFormSheet: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Query(MealSlotsRequest()) private var slots: MealSlots
    @State private var slot: Slot?
    @State private var menuItem: DrinkMenuItem
    @State private var subtype: String
    @State private var abvText: String
    @State private var volumeText: String
    /// The calories of one custom drink. Not shown for the other types.
    @State private var kcalText: String
    @State private var count: Int
    @State private var alert: AlertMessage?

    let date: LocalDate
    let entry: DrinkEntry?

    /// `slot` is the starting slot of a new drink; an entry keeps its own.
    init(date: LocalDate, entry: DrinkEntry?, slot: Slot? = nil) {
        self.date = date
        self.entry = entry
        _slot = State(initialValue: entry == nil ? slot : entry?.slot)
        let type = entry?.type ?? .beer
        let first = type.subtypes[0]
        let code = entry?.subtype ?? first.code
        _menuItem = State(initialValue: DrinkMenuItem.containing(type: type, code: code))
        _subtype = State(initialValue: code)
        // Up to 3 decimals, so saving an unchanged value doesn't round it.
        _abvText = State(initialValue: (entry?.abv ?? first.defaultABV).map { Format.editable($0) } ?? "")
        _volumeText = State(initialValue: (entry?.volumeMl ?? type.defaultVolume).map { Format.editable($0) } ?? "")
        // The stored kcal are for the whole count.
        let customKcal = entry.flatMap { $0.type == .custom ? $0.kcal / Double($0.count) : nil }
        _kcalText = State(initialValue: customKcal.map { Format.editable($0) } ?? "")
        _count = State(initialValue: entry?.count ?? 1)
    }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    Picker("Type", selection: $menuItem) {
                        ForEach(DrinkMenuItem.all) { Text($0.title).tag($0) }
                    }
                    if showsKind {
                        Picker("Kind", selection: $subtype) {
                            // An entry from a newer build may have a code this
                            // build doesn't know: show it, but Save stays off.
                            if catalogSubtype == nil {
                                Text(subtype).tag(subtype)
                            }
                            ForEach(menuItem.subtypes) { Text($0.title).tag($0.code) }
                        }
                    }
                }
                Section {
                    HStack {
                        Text("Alcohol")
                        TextField("0", text: $abvText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("%").foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Volume")
                        TextField("0", text: $volumeText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text("mL").foregroundStyle(.secondary)
                    }
                    if type == .custom {
                        HStack {
                            // On one line when it fits, leaving room to type.
                            Text("Calories per drink").layoutPriority(1)
                            TextField("0", text: $kcalText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(minWidth: 80)
                            Text("kcal").foregroundStyle(.secondary)
                        }
                    }
                    Stepper("Count: \(count)", value: $count, in: 1...20)
                } footer: {
                    Text(estimateText)
                        .monospacedDigit()
                }
                Section {
                    // The selection is `Slot?`, so every tag must be `Slot?`
                    // too: plain `Slot` tags would never match it.
                    Picker("Meal", selection: $slot) {
                        Text("None").tag(nil as Slot?)
                        ForEach(slots.pickerChoices(keeping: entry?.slot)) { choice in
                            Text(choice.name).tag(Optional(choice.slot))
                        }
                    }
                }
            }
            .navigationTitle(entry == nil ? "Add drink" : "Edit drink")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(values == nil)
                }
            }
            .onChange(of: menuItem) { _, item in
                volumeText = item.type.defaultVolume.map { Format.decimal($0) } ?? ""
                subtype = item.subtypes[0].code
                abvText = item.subtypes[0].defaultABV.map { Format.decimal($0) } ?? ""
                kcalText = ""
            }
            .onChange(of: subtype) { _, _ in
                if let abv = catalogSubtype?.defaultABV {
                    abvText = Format.decimal(abv)
                }
            }
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        }
        .presentationDetents([.medium, .large])
    }

    private var type: DrinkType { menuItem.type }

    private var catalogSubtype: DrinkSubtype? {
        DrinkSubtype.find(type: type, code: subtype)
    }

    /// False when the menu entry has only one kind, so there is nothing to choose.
    /// The entry's own unknown kind is still shown, so it can be replaced.
    private var showsKind: Bool {
        menuItem.subtypes.count > 1
            || (catalogSubtype == nil && type == entry?.type && subtype == entry?.subtype)
    }

    /// The form's values when they can be saved: a known sub-type,
    /// 0 ≤ ABV < 100, a volume above 0, and for a custom drink calories of 0
    /// or more. `customKcal` is nil for the other types.
    private var values: (subtype: DrinkSubtype, abv: Double, volume: Double, customKcal: Double?)? {
        guard let catalogSubtype,
              let abv = Format.parse(abvText), abv >= 0, abv < 100,
              let volume = Format.parse(volumeText), volume > 0
        else { return nil }
        guard type == .custom else { return (catalogSubtype, abv, volume, nil) }
        guard let kcal = Format.parse(kcalText), kcal.isFinite, kcal >= 0 else { return nil }
        return (catalogSubtype, abv, volume, kcal)
    }

    /// "≈ 287 kcal · Carbs 25 g · 2.0 standard drinks". For a custom drink
    /// only the carbs are estimated: "200 kcal · Carbs ≈ 1 g · …".
    private var estimateText: String {
        guard catalogSubtype != nil else { return "Choose a kind of drink from the list." }
        guard let values else {
            return type == .custom
                ? "Enter a volume above 0, an alcohol % from 0 to below 100, and the calories in one drink."
                : "Enter an alcohol % from 0 to below 100, and a volume above 0."
        }
        let drinks = DrinkMath.standardDrinks(abv: values.abv, volume: values.volume, count: count)
        if let customKcal = values.customKcal {
            let custom = DrinkMath.customEstimate(
                kcalPerDrink: customKcal, abv: values.abv, volume: values.volume, count: count)
            return "\(Format.kcal(custom.kcal)) kcal · Carbs ≈ \(Format.whole(custom.carbs)) g · \(Format.standardDrinks(drinks))"
        }
        let estimate = DrinkMath.estimate(subtype: values.subtype, abv: values.abv, volume: values.volume, count: count)
        return "≈ \(Format.kcal(estimate.kcal)) kcal · Carbs \(Format.whole(estimate.carbs)) g · \(Format.standardDrinks(drinks))"
    }

    private func save() {
        guard let values else { return }
        do {
            if let id = entry?.id {
                try database.updateDrink(
                    id: id, type: type, subtype: values.subtype.code, abv: values.abv, volume: values.volume, count: count,
                    slot: slot, customKcal: values.customKcal)
            } else {
                try database.addDrink(
                    date: date, type: type, subtype: values.subtype.code, abv: values.abv, volume: values.volume,
                    count: count, slot: slot, customKcal: values.customKcal)
            }
            dismiss()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
