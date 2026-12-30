import GRDBQuery
import SwiftUI

/// Settings → Everyday meals: the meal slots, each opening its list of foods
/// that are added every day.
struct EverydayMealsView: View {
    @Query(EverydayMealsRequest()) private var meals: [EverydayMeal]

    var body: some View {
        ThemedList {
            Section {
                ForEach(meals) { meal in
                    NavigationLink { EverydayMealView(slot: meal.id) } label: { row(meal) }
                }
            } footer: {
                Text("These foods are added to your diary each day, when you open Trim. You can edit or delete them there like any other food.")
            }
        }
        .navigationTitle("Everyday meals")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ meal: EverydayMeal) -> some View {
        LabeledContent {
            if let detail = meal.detail, !detail.items.isEmpty {
                HStack {
                    if detail.isPartial {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityLabel("An item needs fixing")
                    }
                    Text("\(Format.kcal(detail.totalKcal)) kcal")
                }
            } else {
                Text("None")
            }
        } label: {
            Text(meal.slot.name)
        }
    }
}

/// One meal slot's everyday foods: tap one to change its amount, swipe to
/// delete it, "Add food" through the food picker, and the switch for days Trim
/// isn't opened. Every change is saved as it's made and counts from tomorrow.
private struct EverydayMealView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @Query(EverydayMealsRequest()) private var meals: [EverydayMeal]
    @State private var sheet: Sheet?
    @State private var alert: AlertMessage?

    let slot: Slot

    private enum Sheet: Identifiable {
        case add(mealID: Int64)
        case edit(itemID: Int64)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let itemID): "edit-\(itemID)"
            }
        }
    }

    var body: some View {
        let meal = meals.first { $0.id == slot }
        ThemedList {
            if let meal {
                foods(meal)
                Section {
                    Toggle("Add on days Trim isn't opened", isOn: Binding(
                        get: { meal.fillsMissedDays },
                        set: { fills in
                            perform { try database.setFillsMissedDays(fills, slot: slot, today: appState.today) }
                        }))
                } footer: {
                    Text("Fills in up to \(AppDatabase.everydayWindow) missed days the next time you open Trim. Those days then count in your weekly averages, even with nothing else logged.")
                }
            }
        }
        .navigationTitle(meal?.slot.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add(let mealID):
                AddFoodSheet(
                    destination: .meal(id: mealID, name: meal?.slot.name ?? "", isRecipe: false), onDone: close)
            case .edit(let itemID):
                NavigationStack {
                    AmountSheet(mode: .editMealItem(itemID: itemID), onDone: close)
                }
            }
        }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    private func foods(_ meal: EverydayMeal) -> some View {
        Section {
            ForEach(meal.items) { item in
                Button { sheet = .edit(itemID: item.id) } label: {
                    MealItemRow(item: item)
                }
                .foregroundStyle(.primary)
            }
            .onDelete { offsets in
                let ids = offsets.map { meal.items[$0].id }
                perform {
                    for id in ids { try database.deleteMealItem(id: id) }
                }
            }
            Button {
                perform { sheet = .add(mealID: try database.everydayMealID(slot: slot, today: appState.today)) }
            } label: {
                Label("Add food", systemImage: "plus")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if meal.detail?.isPartial == true {
                    Text("Items marked ⚠︎ aren't added: the amount no longer fits the food, or the recipe has no ingredients.")
                }
                Text("Added every day. Changes start tomorrow.")
            }
        }
    }

    private func close() {
        sheet = nil
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
