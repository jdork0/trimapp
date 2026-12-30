import SwiftUI

/// What a file that Trim was opened with holds, or why it can't be read.
/// Nothing is saved until Add.
struct SharedItemSheet: View {
    let opened: AppState.OpenedFile

    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Environment(\.lineArt) private var lineArt
    @Environment(\.boxContrast) private var boxContrast
    @State private var isAdded = false
    @State private var alert: AlertMessage?

    var body: some View {
        NavigationStack {
            Group {
                switch opened.result {
                case .success(let item):
                    if isAdded {
                        ContentUnavailableView(
                            "Added", systemImage: "checkmark.circle",
                            description: Text("Find it in the Foods tab, under \(item.kind)s."))
                    } else {
                        preview(item)
                    }
                case .failure(let error):
                    ContentUnavailableView(
                        "Couldn't open this file", systemImage: "exclamationmark.triangle",
                        description: Text(error.localizedDescription))
                }
            }
            .background { if lineArt { LineArt.page(boxContrast).ignoresSafeArea() } }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    private var title: String {
        guard case .success(let item) = opened.result else { return "Shared file" }
        return "Shared \(item.kind.lowercased())"
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if case .success(let item) = opened.result, !isAdded {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") { add(item) }
            }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    private func preview(_ item: SharedItem) -> some View {
        ThemedForm {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.headline)
                    if case .food(let food) = item, let brand = food.brand {
                        Text(brand).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if case .group(let group) = item, let servings = group.servings {
                    LabeledContent("Servings", value: Format.editable(servings))
                }
            } footer: {
                if case .group(let group) = item,
                   (try? database.hasGroup(named: group.name, isRecipe: group.isRecipe)) == true {
                    Text("You already have a \(item.kind.lowercased()) with this name. Adding this one keeps both.")
                }
            }

            Section("In \(item.nutrientsBasis)") {
                LabeledContent("Calories", value: "\(Format.kcal(item.nutrients.kcal)) kcal")
                LabeledContent("Macros (g)", value: Format.macros(item.nutrients))
            }

            if !item.items.isEmpty {
                Section(item.kind == "Recipe" ? "Ingredients" : "Items") {
                    ForEach(Array(item.items.enumerated()), id: \.offset) { _, entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.item.name)
                                Text(entry.amountText).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Format.kcal(entry.totals?.kcal ?? 0)).monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    /// Runs at once on the main thread and then replaces the button, so a
    /// second tap can't add the item twice.
    private func add(_ item: SharedItem) {
        guard !isAdded else { return }
        do {
            try database.add(item)
            isAdded = true
        } catch {
            alert = AlertMessage(title: "Couldn't add", error: error)
        }
    }
}
