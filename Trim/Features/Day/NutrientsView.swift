import SwiftUI

/// The Nutrients sheet for a day, one meal slot, or a week's average per
/// day: the Nutrition Facts lines as totals, in label order, without hidden
/// nutrients. Unknown values count as 0.
struct NutrientsView: View {
    @Environment(\.dismiss) private var dismiss

    /// "Tue, Dec 8", the slot's name, or the week's dates.
    let title: String
    /// Worked out by the caller: `NutrientTotals.compute`, averaged for a
    /// week.
    let totals: NutrientTotals
    /// The footer, such as what a week's average counts.
    var note: String? = nil
    let settings: AppSettings
    /// Health Canada's daily amounts. Empty for a meal, which isn't a whole
    /// day, and while targets are off.
    var targets: [NutrientField: NutrientTarget] = [:]

    var body: some View {
        let visible = Set(settings.visibleNutrients)
        let rows = totals.rows.filter { $0.field.map(visible.contains) ?? true }
        NavigationStack {
            ThemedList {
                Section {
                    LabeledContent("Calories", value: "\(Format.kcal(totals.kcal)) kcal")
                        .monospacedDigit()
                    ForEach(rows, id: \.title) { row in
                        content(row)
                            .monospacedDigit()
                            .padding(.leading, row.indented ? 16 : 0)
                    }
                } footer: {
                    if let note { Text(note) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private func content(_ row: NutrientTotals.Row) -> some View {
        if let target = row.field.flatMap({ targets[$0] }) {
            LabeledContent(row.title, value: Format.nutrient(row.total, of: target, unit: row.unit))
                // One VoiceOver stop: "Fibre, 20 of 25 g".
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.title), \(Format.spokenNutrient(row.total, of: target, unit: row.unit))")
        } else {
            LabeledContent(row.title, value: "\(Format.nutrient(row.total, unit: row.unit)) \(row.unit)")
        }
    }
}
