import Combine
import Foundation
import GRDB
import GRDBQuery

/// What the Week screen shows: the summary, whose rows carry each day's
/// goal, the settings for the exercise mode and week start, and the
/// nutrients' average per day.
struct WeekData: Hashable, Sendable {
    var summary: WeekSummary
    var settings: AppSettings
    /// The counted days' entries and drinks, divided by `countedDays`, so
    /// its calories and macros equal the summary's averages (G7). Nil when
    /// no day counts. Worked out whether or not nutrients are tracked.
    var nutrients: NutrientTotals? = nil
    /// Every step of each day that has any, workouts included. Empty while
    /// steps are off.
    var steps: [LocalDate: Int] = [:]

    static let empty = WeekData(summary: .empty, settings: .defaults)
}

/// Observes the week that `weekContaining` is in, its goals, and the
/// settings. The week start setting decides which 7 days that is.
struct WeekRequest: ValueObservationQueryable {
    var weekContaining: LocalDate
    var today: LocalDate

    static var defaultValue: WeekData { .empty }

    func fetch(_ db: Database) throws -> WeekData {
        let settings = try AppSettings.fetch(db)
        let start = settings.weekStart.firstDay(ofWeekContaining: weekContaining)
        let end = start.adding(days: WeekSummary.days - 1)
        let inRange = Column("date") >= start && Column("date") <= end
        let entries = try LogEntry.filter(inRange).fetchAll(db)
        // With exercise off, its entries are kept but neither shown nor
        // counted, so they aren't fetched.
        let exercise = try settings.exerciseMode == .off ? [] : ExerciseEntry.filter(inRange).fetchAll(db)
        let drinks = try DrinkEntry.filter(inRange).fetchAll(db)
        let steps = try settings.showsSteps ? DaySteps.filter(inRange).fetchAll(db) : []

        let entriesByDate = Dictionary(grouping: entries, by: \.date)
        let exerciseByDate = Dictionary(grouping: exercise, by: \.date)
        let drinksByDate = Dictionary(grouping: drinks, by: \.date)
        let stepsByDate = Dictionary(uniqueKeysWithValues: steps.map { ($0.date, $0) })
        var totals: [LocalDate: DayTotals] = [:]
        let dates = Set(entriesByDate.keys).union(exerciseByDate.keys).union(drinksByDate.keys).union(stepsByDate.keys)
        for date in dates {
            totals[date] = DayTotals.compute(
                entries: entriesByDate[date] ?? [], exercise: exerciseByDate[date] ?? [],
                drinks: drinksByDate[date] ?? [], steps: stepsByDate[date], stepBaseline: settings.stepBaseline)
        }
        let summary = WeekSummary.compute(
            totals: totals, startingOn: start, today: today, goals: try GoalHistory.fetch(db))
        // Only the counted days, as for the averages: an entry on a day with
        // 0 kcal, such as black coffee, would otherwise add its nutrients
        // without adding a day.
        let countedDates = Set(summary.rows.filter(\.counted).map(\.date))
        let nutrients = summary.countedDays == 0 ? nil : NutrientTotals.compute(
            entries: entries.filter { countedDates.contains($0.date) },
            drinks: drinks.filter { countedDates.contains($0.date) }
        ).averaged(over: summary.countedDays)
        return WeekData(summary: summary, settings: settings, nutrients: nutrients, steps: stepsByDate.mapValues(\.steps))
    }
}
