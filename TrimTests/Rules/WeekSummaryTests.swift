import XCTest
@testable import Trim

final class WeekSummaryTests: XCTestCase {
    private let today = LocalDate(year: 2026, month: 12, day: 8)

    private func totals(
        kcal: Double, protein: Double = 0, fat: Double = 0, carbs: Double = 0,
        exercise: Double = 0
    ) -> DayTotals {
        DayTotals(foodKcal: kcal, protein: protein, fat: fat, carbs: carbs, exerciseKcal: exercise)
    }

    private func day(_ offset: Int) -> LocalDate {
        today.adding(days: offset)
    }

    // MARK: Goals

    /// A week starting `day(-6)` with these goal changes.
    private func week(goals: (Int, Double?)...) -> WeekSummary {
        WeekSummary.compute(
            totals: [:], startingOn: day(-6), today: today,
            goals: GoalHistory(changes: goals.map { GoalHistory.Change(effectiveDate: day($0.0), goalKcal: $0.1) }))
    }

    func testOneGoalAllWeekIsUniform() {
        let summary = week(goals: (-20, 2000))
        XCTAssertEqual(summary.rows.map(\.goal), Array(repeating: 2000, count: 7))
        XCTAssertEqual(summary.uniformGoal, 2000)
        XCTAssertEqual(summary.goalRange, 2000...2000)
    }

    func testNoGoalsGivesNoUniformGoalOrRange() {
        let summary = week()
        XCTAssertNil(summary.uniformGoal)
        XCTAssertNil(summary.goalRange)
    }

    func testAChangeMidWeekGivesARange() {
        let summary = week(goals: (-20, 2200), (-2, 1900))
        XCTAssertEqual(summary.rows.map(\.goal), [2200, 2200, 2200, 2200, 1900, 1900, 1900])
        XCTAssertNil(summary.uniformGoal)
        XCTAssertEqual(summary.goalRange, 1900...2200)
    }

    /// Cleared after the first day: one day has a goal, so the chart draws a
    /// point and the key a single value.
    func testOneDayWithAGoal() {
        let summary = week(goals: (-20, 2000), (-5, nil))
        XCTAssertEqual(summary.rows.compactMap(\.goal), [2000])
        XCTAssertNil(summary.uniformGoal)
        XCTAssertEqual(summary.goalRange, 2000...2000)
    }

    /// A stretch with the goal cleared, then a new goal: the cleared days
    /// have none, and the range covers both goals.
    func testAClearedStretchMidWeek() {
        let summary = week(goals: (-20, 2000), (-4, nil), (-1, 1800))
        XCTAssertEqual(summary.rows.map(\.goal), [2000, 2000, nil, nil, nil, 1800, 1800])
        XCTAssertNil(summary.uniformGoal)
        XCTAssertEqual(summary.goalRange, 1800...2000)
    }

    /// CUJ 7: 5 days with food, one with only exercise, one with nothing.
    func testFiveOfSevenDaysCount() {
        let summary = WeekSummary.compute(
            totals: [
                day(-6): totals(kcal: 1800),
                day(-5): totals(kcal: 2000, exercise: 300),
                day(-4): totals(kcal: 0, exercise: 500),
                day(-2): totals(kcal: 1600),
                day(-1): totals(kcal: 2200, exercise: 200),
                day(0): totals(kcal: 1400),
            ],
            startingOn: day(-6), today: today)

        XCTAssertEqual(summary.rows.map(\.date), (-6...0).map(day))
        XCTAssertEqual(summary.countedDays, 5)
        XCTAssertEqual(summary.rows.map(\.counted), [true, true, false, false, true, true, true])
        XCTAssertEqual(summary.avgFoodKcal, 9000 / 5)
        // The exercise-only day's 500 is left out with its day.
        XCTAssertEqual(summary.avgNetKcal, (9000 - 500) / 5)
        XCTAssertEqual(summary.rows[2].totals.exerciseKcal, 500)
        XCTAssertEqual(summary.rows[3].totals, .empty, "a missing date gives empty totals")
    }

    func testTotalStandardDrinksAddsUpTheSevenDays() {
        var withDrinks = totals(kcal: 300)
        withDrinks.standardDrinks = 2
        var more = totals(kcal: 150)
        more.standardDrinks = 1.5
        let summary = WeekSummary.compute(
            totals: [day(-7): withDrinks, day(-3): withDrinks, day(0): more], startingOn: day(-6), today: today)
        XCTAssertEqual(summary.totalStandardDrinks, 3.5, accuracy: 1e-9, "the day before the range is left out")
    }

    /// A day with only a drink has food kcal above 0, so it counts (Rule 6).
    func testDrinkOnlyDayCounts() {
        var drinkOnly = totals(kcal: 143)
        drinkOnly.standardDrinks = 1
        let summary = WeekSummary.compute(
            totals: [day(-1): totals(kcal: 1857), day(0): drinkOnly], startingOn: day(-6), today: today)
        XCTAssertEqual(summary.countedDays, 2)
        XCTAssertEqual(summary.avgFoodKcal, 1000)
    }

    /// A pre-logged future day counts once it has food; an empty one doesn't.
    func testFutureDaysWithFoodAreCounted() {
        let summary = WeekSummary.compute(
            totals: [day(-1): totals(kcal: 1500), day(1): totals(kcal: 900), day(2): totals(kcal: 0, exercise: 200)],
            startingOn: day(-3), today: today)
        XCTAssertEqual(summary.countedDays, 2)
        XCTAssertEqual(summary.avgFoodKcal, 1200)
        XCTAssertEqual(summary.rows.filter(\.isFuture).map(\.date), [day(1), day(2), day(3)])
        XCTAssertEqual(summary.rows.filter(\.counted).map(\.date), [day(-1), day(1)])
    }

    func testTodayCountsOnlyWithFood() {
        let empty = WeekSummary.compute(totals: [day(0): totals(kcal: 0, exercise: 300)], startingOn: day(-6), today: today)
        XCTAssertEqual(empty.countedDays, 0)
        let logged = WeekSummary.compute(totals: [day(0): totals(kcal: 250)], startingOn: day(-6), today: today)
        XCTAssertEqual(logged.countedDays, 1)
        XCTAssertTrue(logged.rows.last!.counted)
    }

    func testNoCountedDaysGivesNilAverages() {
        let summary = WeekSummary.compute(totals: [:], startingOn: day(-6), today: today)
        XCTAssertEqual(summary.countedDays, 0)
        XCTAssertNil(summary.avgFoodKcal)
        XCTAssertNil(summary.avgNetKcal)
        XCTAssertNil(summary.avgProtein)
        XCTAssertNil(summary.avgFat)
        XCTAssertNil(summary.avgCarbs)
        XCTAssertEqual(summary.rows.count, 7)
    }

    func testMacroAveragesUseCountedDaysOnly() {
        let summary = WeekSummary.compute(
            totals: [
                day(-1): totals(kcal: 1000, protein: 60, fat: 30),
                day(0): totals(kcal: 1000, protein: 40, fat: 50),
                // Not counted, so its carbs don't count either.
                day(-3): totals(kcal: 0, carbs: 20),
            ],
            startingOn: day(-6), today: today)
        XCTAssertEqual(summary.avgProtein, 50)
        XCTAssertEqual(summary.avgFat, 40)
        XCTAssertEqual(summary.avgCarbs, 0)
    }

    func testNetAverageIsTheMeanOfFoodMinusExercise() {
        let summary = WeekSummary.compute(
            totals: [day(-1): totals(kcal: 2000, exercise: 600), day(0): totals(kcal: 1800)],
            startingOn: day(-6), today: today)
        XCTAssertEqual(summary.avgNetKcal, ((2000 - 600) + 1800) / 2)
    }

    // MARK: Total or net

    func testTotalAndNetForADay() {
        let summary = WeekSummary.compute(
            totals: [day(-1): totals(kcal: 2000, exercise: 600), day(0): totals(kcal: 0, exercise: 500)],
            startingOn: day(-6), today: today)
        XCTAssertEqual(summary.rows.map { $0.kcal(.total) }, [0, 0, 0, 0, 0, 2000, 0])
        XCTAssertEqual(summary.rows.map { $0.kcal(.net) }, [0, 0, 0, 0, 0, 1400, -500])
    }

    func testTotalAndNetAverages() {
        let summary = WeekSummary.compute(
            totals: [day(-1): totals(kcal: 2000, exercise: 600), day(0): totals(kcal: 1800)],
            startingOn: day(-6), today: today)
        XCTAssertEqual(summary.average(.total), 1900)
        XCTAssertEqual(summary.average(.net), 1600)
    }

    func testNetAverageBelowZero() {
        let summary = WeekSummary.compute(
            totals: [day(0): totals(kcal: 200, exercise: 500)], startingOn: day(-6), today: today)
        XCTAssertEqual(summary.average(.total), 200)
        XCTAssertEqual(summary.average(.net), -300)
    }

    func testNoCountedDaysGivesNoAverageForEither() {
        let summary = WeekSummary.compute(
            totals: [day(0): totals(kcal: 0, exercise: 300)], startingOn: day(-6), today: today)
        XCTAssertNil(summary.average(.total))
        XCTAssertNil(summary.average(.net))
    }

    func testNetIsUsableOnlyWhenExerciseAddsToTheBudget() {
        XCTAssertEqual(WeekCalories.net.usable(mode: .addsToBudget), .net)
        XCTAssertEqual(WeekCalories.net.usable(mode: .trackedOnly), .total)
        XCTAssertEqual(WeekCalories.net.usable(mode: .off), .total)
        for mode in ExerciseMode.allCases {
            XCTAssertEqual(WeekCalories.total.usable(mode: mode), .total)
        }
    }

    // MARK: Week start

    private func date(_ year: Int, _ month: Int, _ day: Int) -> LocalDate {
        LocalDate(year: year, month: month, day: day)
    }

    func testRollingWeekEndsOnTheDay() {
        XCTAssertEqual(WeekStart.rolling.firstDay(ofWeekContaining: today), day(-6))
    }

    /// 2026-12-08 is a Tuesday.
    func testEveryWeekdayStart() {
        let expected: [WeekStart: LocalDate] = [
            .sunday: date(2026, 12, 6),
            .monday: date(2026, 12, 7),
            .tuesday: date(2026, 12, 8),
            .wednesday: date(2026, 12, 2),
            .thursday: date(2026, 12, 3),
            .friday: date(2026, 12, 4),
            .saturday: date(2026, 12, 5),
        ]
        for (start, first) in expected {
            XCTAssertEqual(start.firstDay(ofWeekContaining: today), first, "\(start)")
            XCTAssertEqual(first.weekday, start.weekday, "\(start) starts on its own weekday")
        }
        XCTAssertEqual(expected.count, WeekStart.allCases.count - 1)
    }

    func testTheStartDayIsItsOwnWeeksFirstDay() {
        for start in WeekStart.allCases where start != .rolling {
            let first = start.firstDay(ofWeekContaining: today)
            XCTAssertEqual(start.firstDay(ofWeekContaining: first), first, "\(start)")
            XCTAssertEqual(start.firstDay(ofWeekContaining: first.adding(days: 6)), first, "\(start)")
            XCTAssertEqual(start.firstDay(ofWeekContaining: first.adding(days: 7)), first.adding(days: 7), "\(start)")
        }
    }

    /// 2027-01-03 is a Sunday; its Monday-start week began in 2026.
    func testWeekAcrossTheYearEnd() {
        XCTAssertEqual(WeekStart.monday.firstDay(ofWeekContaining: date(2027, 1, 3)), date(2026, 12, 28))
        XCTAssertEqual(WeekStart.friday.firstDay(ofWeekContaining: date(2027, 1, 3)), date(2027, 1, 1))
        XCTAssertEqual(WeekStart.sunday.firstDay(ofWeekContaining: date(2026, 12, 31)), date(2026, 12, 27))
        let summary = WeekSummary.compute(
            totals: [:], startingOn: WeekStart.monday.firstDay(ofWeekContaining: date(2027, 1, 1)), today: today)
        XCTAssertEqual(summary.rows.map(\.date), (28...31).map { date(2026, 12, $0) } + (1...3).map { date(2027, 1, $0) })
    }

    func testWeekAcrossAMonthEnd() {
        XCTAssertEqual(WeekStart.monday.firstDay(ofWeekContaining: date(2026, 3, 1)), date(2026, 2, 23))
    }

    /// Clocks go forward at 02:00 on 2026-03-08 in Toronto.
    func testWeekAcrossSpringForward() {
        let toronto = Calendar.gregorian(timeZone: TimeZone(identifier: "America/Toronto")!)
        let tuesday = date(2026, 3, 10)
        XCTAssertEqual(WeekStart.monday.firstDay(ofWeekContaining: tuesday, calendar: toronto), date(2026, 3, 9))
        XCTAssertEqual(WeekStart.sunday.firstDay(ofWeekContaining: tuesday, calendar: toronto), date(2026, 3, 8))
        XCTAssertEqual(WeekStart.saturday.firstDay(ofWeekContaining: tuesday, calendar: toronto), date(2026, 3, 7))
        XCTAssertEqual(WeekStart.rolling.firstDay(ofWeekContaining: tuesday, calendar: toronto), date(2026, 3, 4))
    }

    /// The picker lists the weekdays from the phone calendar's first one.
    func testWeekdaysStartOnTheCalendarsFirstWeekday() {
        XCTAssertEqual(
            WeekStart.weekdays(firstWeekday: 1),
            [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday])
        XCTAssertEqual(
            WeekStart.weekdays(firstWeekday: 2),
            [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday])
        XCTAssertEqual(WeekStart.weekdays(firstWeekday: 7).first, .saturday)
        XCTAssertEqual(WeekStart.weekdays(firstWeekday: 2).map(\.weekday), [2, 3, 4, 5, 6, 7, 1])
    }

    /// Paging across midnight can leave the Week screen's day on yesterday.
    /// In a calendar week that is still today's week, so Today isn't shown.
    func testYesterdayAndTodayShareACalendarWeek() {
        let yesterday = today.adding(days: -1)  // Monday 2026-12-07
        XCTAssertEqual(WeekStart.monday.firstDay(ofWeekContaining: yesterday), WeekStart.monday.firstDay(ofWeekContaining: today))
        XCTAssertNotEqual(WeekStart.rolling.firstDay(ofWeekContaining: yesterday), WeekStart.rolling.firstDay(ofWeekContaining: today))
    }
}
