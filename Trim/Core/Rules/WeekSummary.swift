import Foundation

/// Which calories the Week chart shows.
enum WeekCalories: String, CaseIterable, Sendable {
    /// Food, drinks included.
    case total
    /// Food − all exercise, without the exercise percentage and maximum.
    case net

    /// The calories to show: total unless exercise adds to the budget.
    func usable(mode: ExerciseMode) -> WeekCalories {
        mode == .addsToBudget ? self : .total
    }
}

/// One day of the week.
struct WeekDay: Hashable, Sendable {
    var date: LocalDate
    var totals: DayTotals
    /// After today. Shown differently, but counted like any other day.
    var isFuture: Bool
    /// Counted in the averages: food kcal, drinks included, above 0, past,
    /// today or pre-logged on a future day.
    var counted: Bool
    /// The goal for this date (`GoalHistory`), nil with none.
    var goal: Double? = nil

    /// Net is negative when more was burned than eaten.
    func kcal(_ calories: WeekCalories) -> Double {
        switch calories {
        case .total: totals.foodKcal
        case .net: totals.netKcal
        }
    }
}

/// 7 days starting on one date, with averages over the days that have
/// food or drinks logged (G7).
struct WeekSummary: Hashable, Sendable {
    /// Oldest first.
    var rows: [WeekDay]
    var countedDays: Int
    /// Nil when no day counts.
    var avgFoodKcal: Double?
    /// The mean of (food − exercise) over the counted days, whatever the
    /// exercise setting is. With exercise off `WeekRequest` passes in no
    /// exercise, so this equals `avgFoodKcal`.
    var avgNetKcal: Double?
    /// Macro averages in g, with unknown values counted as 0.
    var avgProtein: Double?
    var avgFat: Double?
    var avgCarbs: Double?

    /// The average over the counted days, nil when no day counts.
    func average(_ calories: WeekCalories) -> Double? {
        switch calories {
        case .total: avgFoodKcal
        case .net: avgNetKcal
        }
    }

    /// The goal when all 7 days have the same one, drawn as a rule across
    /// the Week chart. Nil when it changed or a day has none.
    var uniformGoal: Double? {
        let goals = Set(rows.map(\.goal))
        guard goals.count == 1, let only = goals.first else { return nil }
        return only
    }

    /// The lowest to the highest goal of the week, for the chart's key. Nil
    /// when no day has a goal.
    var goalRange: ClosedRange<Double>? {
        let goals = rows.compactMap(\.goal)
        guard let low = goals.min(), let high = goals.max() else { return nil }
        return low...high
    }

    /// Canadian standard drinks over all 7 days.
    var totalStandardDrinks: Double {
        rows.reduce(0) { $0 + $1.totals.standardDrinks }
    }

    static let days = 7

    static let empty = compute(totals: [:], startingOn: LocalDate.today().adding(days: -(days - 1)), today: .today())

    var startDate: LocalDate { rows.first?.date ?? .today() }
    var endDate: LocalDate { rows.last?.date ?? .today() }

    /// A missing date gives empty totals. Each row takes its goal from
    /// `goals`.
    static func compute(
        totals: [LocalDate: DayTotals], startingOn start: LocalDate, today: LocalDate, goals: GoalHistory = .empty
    ) -> WeekSummary {
        let rows = (0..<days).map { offset in
            let date = start.adding(days: offset)
            let dayTotals = totals[date] ?? .empty
            return WeekDay(
                date: date, totals: dayTotals, isFuture: date > today, counted: dayTotals.foodKcal > 0,
                goal: goals.goal(on: date))
        }
        let counted = rows.filter(\.counted).map(\.totals)
        guard !counted.isEmpty else {
            return WeekSummary(
                rows: rows, countedDays: 0, avgFoodKcal: nil, avgNetKcal: nil,
                avgProtein: nil, avgFat: nil, avgCarbs: nil)
        }
        let count = Double(counted.count)
        func average(_ macro: KeyPath<DayTotals, Double>) -> Double {
            counted.reduce(0) { $0 + $1[keyPath: macro] } / count
        }
        return WeekSummary(
            rows: rows,
            countedDays: counted.count,
            avgFoodKcal: counted.reduce(0) { $0 + $1.foodKcal } / count,
            avgNetKcal: counted.reduce(0) { $0 + $1.netKcal } / count,
            avgProtein: average(\.protein),
            avgFat: average(\.fat),
            avgCarbs: average(\.carbs))
    }
}

extension WeekStart {
    /// The first of the 7 days shown for the week that `date` is in:
    /// `date − 6` for `rolling`, otherwise this weekday on or before `date`.
    /// `calendar` only sets the time zone for the day steps, as in
    /// `LocalDate.adding(days:calendar:)`.
    func firstDay(ofWeekContaining date: LocalDate, calendar: Calendar = .current) -> LocalDate {
        guard let start = weekday else { return date.adding(days: -(WeekSummary.days - 1), calendar: calendar) }
        return date.adding(days: -((date.weekday - start + 7) % 7), calendar: calendar)
    }
}
