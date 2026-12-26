import Combine
import Foundation
import GRDB
import GRDBQuery

/// Everything the Day screen shows for one date.
struct DayData: Hashable, Sendable {
    /// Each slot's entries, ordered by `created_at`, then `id`.
    var entriesBySlot: [Slot: [LogEntry]]
    var exercise: [ExerciseEntry]
    /// Every drink of the day, in a slot or not, ordered by `created_at`,
    /// then `id`. The totals and the day's Nutrients count them all.
    var drinks: [DrinkEntry]
    var totals: DayTotals
    var settings: AppSettings
    /// The goal for this date, from `GoalHistory`. `settings.goalKcal` is
    /// the current goal, which past days may not share.
    var goal: Double?
    /// Read with the entries, so a day's slots and entries agree.
    var slots: MealSlots
    /// Workouts of this day that were deleted in Trim and can be restored,
    /// in the order they started. Empty while Apple Health is off.
    var deletedWorkouts: [DeletedWorkout] = []
    /// The macro split for this date, from `MacroGoalHistory`.
    var macroGoals: MacroGoals? = nil
    /// Nil while steps are off, and on a day without any.
    var steps: DaySteps? = nil

    static let empty = DayData(
        entriesBySlot: [:], exercise: [], drinks: [], totals: .empty, settings: .defaults, goal: nil, slots: .defaults)

    /// The slots shown on this day, in order: visible ones, and hidden ones
    /// that have entries or drinks.
    var daySlots: [MealSlot] {
        slots.daySlots(used: usedSlots)
    }

    /// The slots that have an entry or a drink on this day.
    var usedSlots: Set<Slot> {
        Set(entriesBySlot.filter { !$0.value.isEmpty }.keys).union(drinks.compactMap(\.slot))
    }

    func entries(in slot: Slot) -> [LogEntry] {
        entriesBySlot[slot] ?? []
    }

    /// The drinks listed in a slot, in `drinks` order.
    func drinks(in slot: Slot) -> [DrinkEntry] {
        drinks.filter { $0.slot == slot }
    }

    /// The drinks with no slot, listed in the Alcohol section.
    var drinksWithoutSlot: [DrinkEntry] {
        drinks.filter { $0.slot == nil }
    }

    /// The synced workouts that don't count because they overlap another
    /// one: each one's Health ID, and the app that recorded the other.
    var uncountedWorkouts: [String: String] {
        WorkoutOverlap.uncounted(exercise)
    }

    /// The day's macro targets, from its calorie goal without exercise. Nil
    /// without a calorie goal or a split.
    var macroTargets: MacroGrams? {
        guard let goal else { return nil }
        return macroGoals?.grams(forKcal: goal)
    }

    var remaining: Double? {
        totals.remaining(
            goal: goal, mode: settings.exerciseMode,
            percent: settings.exercisePercent, maxKcal: settings.exerciseMaxKcal)
    }

    /// Food as a part of the budget, which is the goal and the exercise added
    /// to it: above 1 when over, nil with no goal.
    var budgetProgress: Double? {
        guard let remaining else { return nil }
        let budget = totals.foodKcal + remaining
        return budget > 0 ? totals.foodKcal / budget : nil
    }

    /// The exercise kcal that add to the budget after the percentage and
    /// maximum.
    var countedExercise: Double {
        totals.countedExercise(
            mode: settings.exerciseMode, percent: settings.exercisePercent, maxKcal: settings.exerciseMaxKcal)
    }

    /// The exercise kcal in the day summary: what adds to the budget, so the
    /// summary's figures add up to `remaining`. With no budget for it to add
    /// to (tracked only, or no goal), everything logged.
    var summaryExercise: Double {
        guard settings.exerciseMode == .addsToBudget, goal != nil else { return totals.exerciseKcal }
        return countedExercise
    }
}

/// Observes one day's entries, exercise, drinks, totals, settings, goal and
/// slots.
struct DayRequest: ValueObservationQueryable {
    var date: LocalDate

    static var defaultValue: DayData { .empty }

    func fetch(_ db: Database) throws -> DayData {
        let settings = try AppSettings.fetch(db)
        let entries = try LogEntry
            .filter(Column("date") == date)
            .order(Column("created_at"), Column("id"))
            .fetchAll(db)
        // With exercise off, its entries are kept but neither shown nor
        // counted, so they aren't fetched.
        let exercise = try settings.exerciseMode == .off ? [] : ExerciseEntry
            .filter(Column("date") == date)
            .order(Column("created_at"), Column("id"))
            .fetchAll(db)
        let drinks = try DrinkEntry
            .filter(Column("date") == date)
            .order(Column("created_at"), Column("id"))
            .fetchAll(db)
        let slots = try MealSlots.fetch(db)
        let deletedWorkouts = try settings.exerciseMode == .off || settings.healthSince == nil ? [] : DeletedWorkout
            .filter(Column("date") == date)
            .order(Column("start_at"), Column("health_uuid"))
            .fetchAll(db)
        let steps = try settings.showsSteps ? DaySteps.fetchOne(db, key: date) : nil
        return DayData(
            entriesBySlot: Dictionary(grouping: entries, by: \.slot),
            exercise: exercise,
            drinks: drinks,
            totals: DayTotals.compute(
                entries: entries, exercise: exercise, drinks: drinks,
                steps: steps, stepBaseline: settings.stepBaseline),
            settings: settings,
            goal: try GoalHistory.fetch(db).goal(on: date),
            slots: slots,
            deletedWorkouts: deletedWorkouts,
            macroGoals: try MacroGoalHistory.fetch(db).goals(on: date),
            steps: steps)
    }
}
