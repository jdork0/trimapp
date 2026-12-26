import GRDBQuery
import SwiftUI

/// Every weigh-in, opened from the Weight tab. Typed ones can be edited; those
/// from Apple Health only deleted, and restored from Deleted readings.
struct WeightReadingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Query(WeightRequest()) private var data: WeightData
    /// The typed weigh-in being edited.
    @State private var edited: WeighIn?
    /// The weigh-in from Apple Health that was tapped.
    @State private var synced: WeighIn?
    @State private var alert: AlertMessage?

    private var showsBodyFat: Bool { data.settings.bodyFatEnabled }

    var body: some View {
        ThemedList {
            WeighInSections(data: data, today: appState.today, onTap: open, onDelete: delete)
        }
        .navigationTitle("All readings")
        .navigationBarTitleDisplayMode(.inline)
        // The Weight tab says what to do without readings.
        .onChange(of: data.weighIns.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
        .sheet(item: $edited) { WeightFormSheet(weighIn: $0, showsBodyFat: showsBodyFat) }
        .alert(
            synced.map { Format.weighIn($0, showsBodyFat: showsBodyFat) } ?? "",
            isPresented: Binding(get: { synced != nil }, set: { if !$0 { synced = nil } }), presenting: synced
        ) { weighIn in
            Button("Delete", role: .destructive) { delete(weighIn) }
            Button("Cancel", role: .cancel) {}
        } message: { weighIn in
            Text("From \(weighIn.sourceName ?? "Apple Health"). Readings from Apple Health can't be edited in Trim. You can delete this reading from Trim and add the right values yourself. It stays in Apple Health.")
        }
        // On its own view: a view shows only one of two alerts.
        .background {
            Color.clear.alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
        }
    }

    private func open(_ weighIn: WeighIn) {
        if weighIn.sourceId == nil {
            edited = weighIn
        } else {
            synced = weighIn
        }
    }

    private func delete(_ weighIn: WeighIn) {
        do {
            try database.deleteWeighIn(weighIn)
        } catch {
            alert = AlertMessage(title: "Couldn't delete", error: error)
        }
    }
}

/// Every weigh-in, newest first, in a section per month.
private struct WeighInSections: View {
    let data: WeightData
    let today: LocalDate
    let onTap: (WeighIn) -> Void
    let onDelete: (WeighIn) -> Void

    var body: some View {
        let marked = markedReadings
        ForEach(months, id: \.first?.id) { month in
            Section {
                ForEach(month) { weighIn in
                    Button { onTap(weighIn) } label: {
                        WeighInRow(
                            weighIn: weighIn, showsBodyFat: data.settings.bodyFatEnabled,
                            isOnGraph: weighIn.weight?.id.map(marked.contains) ?? false, today: today)
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button("Delete", role: .destructive) { onDelete(weighIn) }
                    }
                }
            } header: {
                if let day = month.first?.date {
                    Text(day.noonDate.formatted(.dateTime.month(.wide).year()))
                }
            }
        }
    }

    /// The lines are sorted by day, so each month's are together.
    private var months: [[WeighIn]] {
        var months: [[WeighIn]] = []
        for weighIn in data.weighIns {
            if let last = months.last?.first?.date, last.year == weighIn.date.year, last.month == weighIn.date.month {
                months[months.count - 1].append(weighIn)
            } else {
                months.append([weighIn])
            }
        }
        return months
    }

    /// The weights that the graph uses, on days with several.
    private var markedReadings: Set<Int64> {
        var count: [LocalDate: Int] = [:]
        for weighIn in data.weighIns {
            if let weight = weighIn.weight {
                count[weight.date, default: 0] += 1
            }
        }
        return Set(data.summary.weight.points.filter { count[$0.date, default: 0] > 1 }.compactMap(\.readingID))
    }
}

private struct WeighInRow: View {
    @Environment(\.lineArt) private var lineArt
    @Environment(\.dynamicTypeSize) private var textSize
    let weighIn: WeighIn
    let showsBodyFat: Bool
    let isOnGraph: Bool
    let today: LocalDate

    var body: some View {
        let row = AnyLayout.row(at: textSize)
        row {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Format.monthDay(weighIn.date, today: today)), \(Format.time(weighIn.takenAt, utcOffset: weighIn.utcOffset))")
                Group {
                    if weighIn.sourceId == nil {
                        Text("Added in Trim")
                    } else {
                        ReadingSource(name: weighIn.sourceName)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: textSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                if let weight = weighIn.weight {
                    HStack {
                        if isOnGraph {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 7))
                                .foregroundStyle(lineArt ? LineArt.ink : Color.accentColor)
                                .accessibilityLabel("Used on the graph")
                        }
                        Text(Format.weight(weight.value))
                    }
                }
                if showsBodyFat, let bodyFat = weighIn.bodyFat {
                    Text(Format.bodyFat(bodyFat.value))
                        .foregroundStyle(weighIn.weight == nil ? .primary : .secondary)
                }
            }
            .monospacedDigit()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
