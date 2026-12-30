import GRDBQuery
import SwiftUI

/// The Weight tab: the latest values with their changes since the starting date,
/// the charts, and links to every weigh-in and to the deleted ones.
struct WeightView: View {
    @Environment(AppState.self) private var appState
    @Query(WeightRequest()) private var data: WeightData
    @AppStorage("weightRange") private var range = WeightRange.month

    private enum Sheet: Identifiable {
        case add, start

        var id: Self { self }
    }

    @State private var sheet: Sheet?

    private var settings: AppSettings { data.settings }

    var body: some View {
        NavigationStack {
            ThemedList {
                if data.weighIns.isEmpty {
                    emptySection
                } else {
                    Section {
                        WeightHeadline(data: data, today: appState.today)
                            .boxedRow(isFirst: true, isLast: false)
                        startButton
                            .boxedRow(isFirst: false, isLast: true)
                    } header: {
                        UntitledBoxHeader()
                    }
                    chartSection
                }
                if !data.weighIns.isEmpty || data.hasDeleted {
                    Section {
                        if !data.weighIns.isEmpty {
                            NavigationLink { WeightReadingsView() } label: {
                                LabeledContent("All readings", value: data.weighIns.count.formatted())
                            }
                            .boxedRow(isFirst: true, isLast: !data.hasDeleted)
                        }
                        if data.hasDeleted {
                            NavigationLink("Deleted readings") { DeletedReadingsView() }
                                .boxedRow(isFirst: data.weighIns.isEmpty, isLast: true)
                        }
                    } header: {
                        UntitledBoxHeader()
                    }
                }
            }
            .navigationTitle("Weight")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { sheet = .add } label: {
                        Image(systemName: "plus").accessibilityLabel("Add reading")
                    }
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .add: WeightFormSheet(weighIn: nil, showsBodyFat: settings.bodyFatEnabled)
                case .start: WeightStartSheet(start: settings.weightStart, today: appState.today)
                }
            }
        }
    }

    // MARK: Sections

    /// The text is true while importing, after a failed sync and without
    /// access, so no state is needed to tell them apart.
    private var emptySection: some View {
        Section {
            ContentUnavailableView {
                Label("No readings", systemImage: "scalemass")
            } description: {
                Text(settings.weightHealth
                    ? "Readings from Apple Health appear here after the first import. If none appear, check Trim's access in iOS Settings > Privacy & Security > Health. Trim tries again each time you open it."
                    : "Add a reading to begin.")
            } actions: {
                Button("Add reading") { sheet = .add }
            }
            .boxedRow(isFirst: true, isLast: true)
        } header: {
            UntitledBoxHeader()
        }
    }

    private var startButton: some View {
        Button {
            sheet = .start
        } label: {
            if let start = settings.weightStart {
                Text("Starting date: \(Format.monthDay(start, today: appState.today))").lineArtAction()
            } else {
                Text("Set a starting date").lineArtAction()
            }
        }
    }

    private var chartSection: some View {
        let start = settings.weightStart
        let shown = range.usable(hasStart: start != nil)
        return Section {
            // The stored choice stays while there is no starting date, so
            // "Start" returns with the next one.
            Picker("Range", selection: Binding(get: { shown }, set: { range = $0 })) {
                ForEach(WeightRange.allCases.filter { $0 != .sinceStart || start != nil }, id: \.self) { range in
                    Text(range.label).accessibilityLabel(range.spokenLabel).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .listRowSeparator(.hidden)
            .boxedRow(isFirst: true, isLast: false)
            WeightChart(
                window: data.summary.weight.window(shown, start: start, today: appState.today), kind: .weight)
                .boxedRow(isFirst: false, isLast: !settings.bodyFatEnabled)
            if settings.bodyFatEnabled {
                WeightChart(
                    window: data.summary.bodyFat.window(shown, start: start, today: appState.today), kind: .bodyFat)
                    .boxedRow(isFirst: false, isLast: true)
            }
        } header: {
            UntitledBoxHeader()
        }
    }
}

private extension WeightRange {
    var label: String {
        switch self {
        case .week: "1W"
        case .twoWeeks: "2W"
        case .month: "1M"
        case .threeMonths: "3M"
        case .sinceStart: "Start"
        case .all: "All"
        }
    }

    var spokenLabel: String {
        switch self {
        case .week: "1 week"
        case .twoWeeks: "2 weeks"
        case .month: "1 month"
        case .threeMonths: "3 months"
        case .sinceStart: "Since the starting date"
        case .all: "All time"
        }
    }
}

/// The latest weight, and body fat while it is shown, each with its change since
/// the starting date, and its date, so that an old value never looks like today's.
/// Under the weight, how far it is from the goal weight, if there is one.
private struct WeightHeadline: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let data: WeightData
    let today: LocalDate

    /// The kinds to show, with their points.
    private var kinds: [(kind: WeightKind, series: WeightSeries)] {
        [(.weight, data.summary.weight)] + (data.settings.bodyFatEnabled ? [(.bodyFat, data.summary.bodyFat)] : [])
    }

    var body: some View {
        let row = AnyLayout.row(at: textSize, alignment: .top)
        row {
            ForEach(kinds, id: \.kind) { kind, series in
                if let latest = series.latest {
                    figure(kind, latest, series)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func figure(_ kind: WeightKind, _ latest: WeightPoint, _ series: WeightSeries) -> some View {
        VStack(alignment: .leading) {
            Text(kind.title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.reading(latest.shown, kind: kind)).font(.title2)
                if let change = series.change, let startPoint = series.startPoint {
                    Text(Format.signedChange(change))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        // The number alone wouldn't say what it is.
                        .accessibilityLabel(Format.weightChange(change, kind: kind, from: startPoint, today: today))
                }
            }
            .monospacedDigit()
            // Large text would otherwise wrap "100.2 kg" next to its change.
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(Format.monthDay(latest.date, today: today)).font(.caption).foregroundStyle(.secondary)
            if kind == .weight, let goal = data.settings.goalWeight {
                Text(Format.toGoal(from: latest.value, goal: goal)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The app that recorded a reading, with the heart that marks what came from
/// Apple Health.
struct ReadingSource: View {
    let name: String?

    var body: some View {
        // Not a Label: a list gives its icon a wide column.
        HStack(spacing: 4) {
            Image(systemName: "heart.fill").accessibilityLabel("From Apple Health")
            Text(name ?? "Apple Health")
        }
    }
}

extension AnyLayout {
    /// Side by side, or one above the other at the largest text sizes, which
    /// would break a time or a value in two.
    static func row(at size: DynamicTypeSize, alignment: VerticalAlignment = .center) -> AnyLayout {
        size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: alignment))
    }
}

extension WeightKind {
    var title: String {
        switch self {
        case .weight: "Weight"
        case .bodyFat: "Body fat"
        }
    }
}
