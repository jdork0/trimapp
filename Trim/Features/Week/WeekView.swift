import GRDBQuery
import SwiftUI

/// A week of days: the 7 ending today, or the calendar week with today,
/// as the week start setting says, each time the tab is selected. Shows
/// averages over the days that have food or drinks logged. ‹ › or a swipe
/// page by 7 days. Tapping a day opens it on the Day tab.
struct WeekView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        NavigationStack {
            WeekContent(weekContaining: appState.weekDate, today: appState.today)
                // Swipe left for the next 7 days, right for the previous.
                .pageSwipe(onPage: appState.pageWeek(by:))
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// A child view, so a new day creates a new request. It has the title and
/// toolbar too, because they depend on the week start setting, which only
/// the request reads.
private struct WeekContent: View {
    @Environment(AppState.self) private var appState
    @Query<WeekRequest> private var data: WeekData
    @AppStorage("weekCalories") private var calories = WeekCalories.total
    @State private var showNutrients = false
    private let today: LocalDate

    init(weekContaining: LocalDate, today: LocalDate) {
        self.today = today
        _data = Query(constant: WeekRequest(weekContaining: weekContaining, today: today))
    }

    var body: some View {
        let week = data.summary
        let showsDrinks = week.totalStandardDrinks > 0
        let showsNutrients = data.settings.nutrientsEnabled && week.countedDays > 0 && data.nutrients != nil
        // Net against the goal only makes sense when exercise adds to the
        // budget. The stored choice stays for when it does.
        let showsPicker = data.settings.exerciseMode == .addsToBudget
        ThemedList {
            Section {
                WeekAverages(week: week, settings: data.settings)
                    .boxedRow(isFirst: true, isLast: !showsDrinks && !showsNutrients)
                // A total for the 7 days, not an average: Canada's guidance
                // on alcohol counts standard drinks per week. Its own row, so
                // a divider sets it apart from the averages. Only for a week
                // with drinks.
                if showsDrinks {
                    Text("Weekly total: \(Format.standardDrinks(week.totalStandardDrinks))")
                        .font(.subheadline)
                        .monospacedDigit()
                        .boxedRow(isFirst: false, isLast: !showsNutrients)
                }
                // A Button, as on Day: its own row, with the average per
                // counted day.
                if showsNutrients {
                    Button {
                        showNutrients = true
                    } label: {
                        Label("Nutrients", systemImage: "list.bullet.rectangle")
                    }
                    .boxedRow(isFirst: false, isLast: true)
                }
            } header: {
                UntitledBoxHeader()
            }
            Section {
                if showsPicker {
                    Picker("Calories", selection: $calories) {
                        ForEach(WeekCalories.allCases, id: \.self) { calories in
                            Text(calories.label).tag(calories)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .ownsHorizontalSwipe()
                    .listRowSeparator(.hidden)
                    .boxedRow(isFirst: true, isLast: false)
                }
                // Dragging across the chart selects a day.
                WeekChart(
                    summary: week, calories: calories.usable(mode: data.settings.exerciseMode),
                    exerciseMode: data.settings.exerciseMode)
                    .ownsHorizontalSwipe()
                    .boxedRow(isFirst: !showsPicker, isLast: true)
            } header: {
                UntitledBoxHeader()
            } footer: {
                // Hidden while a goal is set now: a new goal applies from
                // today, so it can't fill in a past week from when the goal
                // was cleared. With no goal now it shows, as general advice.
                if week.rows.allSatisfy({ $0.goal == nil }), data.settings.goalKcal == nil {
                    Text("Set a daily goal in Settings to see the goal line.")
                }
            }
            // Only for a week with steps, so weeks from before they were turned
            // on don't show an empty chart.
            if !data.steps.isEmpty {
                Section {
                    StepsChart(days: week.rows, steps: data.steps, goal: data.settings.stepGoal)
                        .ownsHorizontalSwipe()
                        .boxedRow(isFirst: true, isLast: true)
                } header: {
                    UntitledBoxHeader()
                }
            }
            Section {
                ForEach(week.rows.reversed(), id: \.date) { row in
                    // A tap gesture rather than a Button: in a List a Button
                    // still fires after a drag, so a week swipe would open Day.
                    WeekDayRow(row: row, isToday: row.date == today)
                        .contentShape(.rect)
                        .onTapGesture { open(row.date) }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Opens this day")
                        .accessibilityAction { open(row.date) }
                        // Newest first.
                        .boxedRow(
                            isFirst: row.date == week.rows.last?.date, isLast: row.date == week.rows.first?.date)
                }
            } header: {
                UntitledBoxHeader()
            }
        }
        .navigationTitle(title)
        .sheet(isPresented: $showNutrients) {
            if let nutrients = data.nutrients {
                NutrientsView(
                    title: title, totals: nutrients, note: Format.weekAverageNote(days: week.countedDays),
                    settings: data.settings,
                    targets: data.settings.nutrientTargets(inYear: week.startDate.year))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { appState.pageWeek(by: -1) } label: {
                    Image(systemName: "chevron.left").accessibilityLabel("Previous 7 days")
                }
            }
            if !showsToday {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Today") { appState.weekDate = today }
                }
                // iOS 26 draws neighbouring items in one shared outline;
                // the spacer gives Today its own, apart from ›.
                if #available(iOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { appState.pageWeek(by: 1) } label: {
                    Image(systemName: "chevron.right").accessibilityLabel("Next 7 days")
                }
            }
        }
    }

    /// "Dec 2 – Dec 8".
    private var title: String {
        "\(Format.monthDay(data.summary.startDate)) – \(Format.monthDay(data.summary.endDate))"
    }

    /// Whether the week on screen is today's week: for "7 days ago", the 7
    /// days ending today. Compared by first day, not by `weekDate == today`:
    /// paging across midnight can leave `weekDate` on yesterday while showing
    /// the current calendar week.
    private var showsToday: Bool {
        data.summary.startDate == data.settings.weekStart.firstDay(ofWeekContaining: today)
    }

    /// Shows the day's log on the Day tab.
    private func open(_ date: LocalDate) {
        appState.selectedDate = date
        appState.selectedTab = .day
    }
}

private extension WeekCalories {
    var label: String {
        switch self {
        case .total: "Total"
        case .net: "Net"
        }
    }
}

private struct WeekAverages: View {
    let week: WeekSummary
    let settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(week.countedDays == 0 ? "No days logged" : "\(week.countedDays) of 7 days logged")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let food = week.avgFoodKcal, let net = week.avgNetKcal {
                HStack(alignment: .top) {
                    figure("Average", "\(Format.kcal(food)) kcal")
                    if settings.exerciseMode != .off {
                        figure("With exercise", "\(Format.kcal(net)) kcal")
                    }
                }
                if let protein = week.avgProtein, let fat = week.avgFat, let carbs = week.avgCarbs {
                    Text(Format.macroLine(protein: protein, fat: fat, carbs: carbs))
                        .font(.subheadline)
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WeekDayRow: View {
    let row: WeekDay
    let isToday: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isToday ? "Today, \(Format.monthDay(row.date))" : Format.shortDay(row.date))
                    .fontWeight(isToday ? .semibold : .regular)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer()
            Text("\(Format.kcal(row.totals.foodKcal)) kcal")
                .monospacedDigit()
        }
        .foregroundStyle(row.isFuture ? .tertiary : .primary)
        .accessibilityElement(children: .combine)
    }

    /// The macros when food is logged, then exercise when there is any.
    private var detail: String? {
        var parts: [String] = []
        if row.totals.foodKcal > 0 {
            parts.append(Format.macroLine(protein: row.totals.protein, fat: row.totals.fat, carbs: row.totals.carbs))
        }
        if row.totals.exerciseKcal > 0 {
            parts.append("Exercise \(Format.kcal(row.totals.exerciseKcal)) kcal")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
