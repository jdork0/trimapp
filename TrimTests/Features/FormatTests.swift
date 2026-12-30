import XCTest
@testable import Trim

final class FormatTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")

    func testWholeRoundsToNearestGram() {
        XCTAssertEqual(Format.whole(12.4, locale: locale), "12")
        XCTAssertEqual(Format.whole(12.5, locale: locale), "13")
        XCTAssertEqual(Format.whole(0.3, locale: locale), "0")
        XCTAssertEqual(Format.kcal(143.36, locale: locale), "143")
    }

    func testRemainingKcalHasAMinusSignWhenOver() {
        XCTAssertEqual(Format.remainingKcal(250.4, locale: locale), "250")
        XCTAssertEqual(Format.remainingKcal(-120, locale: locale), "-120")
        XCTAssertEqual(Format.remainingKcal(-1_250.6, locale: locale), "-1,251")
        XCTAssertEqual(Format.remainingKcal(-0.4, locale: locale), "0")
    }

    func testStandardDrinksIsSingularWhenShownAsOne() {
        XCTAssertEqual(Format.standardDrinks(1.0, locale: locale), "1.0 standard drink")
        XCTAssertEqual(Format.standardDrinks(0.9994, locale: locale), "1.0 standard drink")
        XCTAssertEqual(Format.standardDrinks(1.0088, locale: locale), "1.0 standard drink")
        XCTAssertEqual(Format.standardDrinks(0.5, locale: locale), "0.5 standard drinks")
        XCTAssertEqual(Format.standardDrinks(1.4, locale: locale), "1.4 standard drinks")
        XCTAssertEqual(Format.standardDrinks(2.0, locale: locale), "2.0 standard drinks")
    }

    func testEditableKeepsUpToThreeDecimals() {
        XCTAssertEqual(Format.editable(4.25, locale: locale), "4.25")
        XCTAssertEqual(Format.editable(5, locale: locale), "5")
        XCTAssertEqual(Format.editable(1250.5, locale: locale), "1250.5")
        XCTAssertEqual(Format.parse(Format.editable(4.25, locale: locale), locale: locale), 4.25)
    }

    func testOneDecimalAlwaysShowsTheDecimal() {
        XCTAssertEqual(Format.oneDecimal(2, locale: locale), "2.0")
        XCTAssertEqual(Format.oneDecimal(7.25, locale: locale), "7.3")
    }

    func testMacroLineRoundsToWholeGramsWithoutAPartialMark() {
        XCTAssertEqual(
            Format.macroLine(protein: 19.6, fat: 9.4, carbs: 30.5, locale: locale),
            "Protein 20 g · Fat 9 g · Carbs 31 g")
    }

    func testNutrientShowsOneDecimalForSmallGramsOnly() {
        XCTAssertEqual(Format.nutrient(0.04, unit: "g", locale: locale), "0")
        XCTAssertEqual(Format.nutrient(0.36, unit: "g", locale: locale), "0.4")
        XCTAssertEqual(Format.nutrient(3, unit: "g", locale: locale), "3")
        XCTAssertEqual(Format.nutrient(9.84, unit: "g", locale: locale), "9.8")
        XCTAssertEqual(Format.nutrient(12.5, unit: "g", locale: locale), "13")
        XCTAssertEqual(Format.nutrient(433.3, unit: "mg", locale: locale), "433")
        XCTAssertEqual(Format.nutrient(0.7, unit: "mg", locale: locale), "1")
        XCTAssertEqual(Format.nutrient(0.6, unit: "µg", locale: locale), "0.6")
        XCTAssertEqual(Format.nutrient(90.4, unit: "µg", locale: locale), "90")
    }

    func testNutrientAgainstItsTarget() {
        let fibre = NutrientTarget(amount: 25)
        XCTAssertEqual(Format.nutrient(20.2, of: fibre, unit: "g", locale: locale), "20 / 25 g")
        XCTAssertEqual(Format.spokenNutrient(20.2, of: fibre, unit: "g", locale: locale), "20 of 25 g")
        let b12 = NutrientTarget(amount: 2.4)
        XCTAssertEqual(Format.nutrient(0, of: b12, unit: "µg", locale: locale), "0 / 2.4 µg")
        let sodium = NutrientTarget(amount: 2300, isLimit: true)
        XCTAssertEqual(Format.nutrient(1800, of: sodium, unit: "mg", locale: locale), "1,800 / 2,300 mg limit")
        XCTAssertEqual(Format.spokenNutrient(1800, of: sodium, unit: "mg", locale: locale), "1,800 mg, limit 2,300 mg")
    }

    private func weekDay(food: Double, exercise: Double, counted: Bool = true) -> WeekDay {
        var totals = DayTotals.empty
        totals.foodKcal = food
        totals.exerciseKcal = exercise
        return WeekDay(date: LocalDate(year: 2026, month: 12, day: 8), totals: totals, isFuture: false, counted: counted)
    }

    func testDayKcalShowsNetOnlyWhenExerciseAddsToTheBudget() {
        let day = weekDay(food: 2100, exercise: 300)
        XCTAssertEqual(Format.dayKcal(day, mode: .addsToBudget, locale: locale), ["2,100 kcal", "Net 1,800 kcal"])
        XCTAssertEqual(Format.dayKcal(day, mode: .trackedOnly, locale: locale), ["2,100 kcal"])
    }

    func testDayKcalShowsNetWithoutExercise() {
        XCTAssertEqual(
            Format.dayKcal(weekDay(food: 1500, exercise: 0), mode: .addsToBudget, locale: locale),
            ["1,500 kcal", "Net 1,500 kcal"])
    }

    func testDayKcalOnAnExerciseOnlyDay() {
        let day = weekDay(food: 0, exercise: 500, counted: false)
        XCTAssertEqual(
            Format.dayKcal(day, mode: .addsToBudget, locale: locale), ["0 kcal", "Net -500 kcal"])
        XCTAssertEqual(Format.dayKcal(day, mode: .trackedOnly, locale: locale), ["0 kcal"])
    }

    func testDayKcalNeverShowsNegativeZero() {
        XCTAssertEqual(
            Format.dayKcal(weekDay(food: 300, exercise: 300.3), mode: .addsToBudget, locale: locale),
            ["300 kcal", "Net 0 kcal"])
    }

    func testDecimalKeepsOnePlace() {
        XCTAssertEqual(Format.decimal(3.25, locale: locale), "3.3")
        XCTAssertEqual(Format.decimal(5, locale: locale), "5")
    }

    func testDeleteSlotWarningGivesItemsAndDays() {
        XCTAssertEqual(
            Format.deleteSlotWarning(name: "Brunch", usage: .init(entries: 12, days: 5)),
            "Delete “Brunch” and its 12 items on 5 days? This can't be undone.")
        XCTAssertEqual(
            Format.deleteSlotWarning(name: "Brunch", usage: .init(entries: 1, days: 1)),
            "Delete “Brunch” and its 1 item on 1 day? This can't be undone.")
        XCTAssertEqual(
            Format.deleteSlotWarning(name: "Brunch", usage: .init(entries: 3, days: 1)),
            "Delete “Brunch” and its 3 items on 1 day? This can't be undone.")
        XCTAssertEqual(
            Format.deleteSlotWarning(name: "Brunch", usage: .init(entries: 3, days: 1, hasEverydayMeal: true)),
            "Delete “Brunch”, its 3 items on 1 day and its everyday foods? This can't be undone.")
        XCTAssertEqual(
            Format.deleteSlotWarning(name: "Brunch", usage: .init(entries: 0, days: 0, hasEverydayMeal: true)),
            "Delete “Brunch” and its everyday foods? This can't be undone.")
    }

    func testRemovedFromMealsNamesEverydayMeals() {
        XCTAssertEqual(Format.removedFromMeals(0, everyday: false), "")
        XCTAssertEqual(Format.removedFromMeals(1, everyday: false), " Also removed from 1 meal.")
        XCTAssertEqual(Format.removedFromMeals(0, everyday: true), " Also removed from your everyday meals.")
        XCTAssertEqual(Format.removedFromMeals(2, everyday: true), " Also removed from 2 meals and your everyday meals.")
    }

    func testWeekAverageNote() {
        XCTAssertEqual(Format.weekAverageNote(days: 1), "Average per day over the 1 day with food or drinks logged.")
        XCTAssertEqual(Format.weekAverageNote(days: 2), "Average per day over the 2 days with food or drinks logged.")
    }

    func testAlcoholHeaderLine() {
        // Listed drinks above 0%: standard drinks, then the listed carbs.
        XCTAssertEqual(
            Format.alcoholHeaderLine(dayStandardDrinks: 2, listedCarbs: 12.4, listsDrinks: true, locale: locale),
            "2.0 standard drinks · Carbs 12 g")
        // One listed 0% drink keeps its carbs.
        XCTAssertEqual(
            Format.alcoholHeaderLine(dayStandardDrinks: 0, listedCarbs: 14, listsDrinks: true, locale: locale),
            "0.0 standard drinks · Carbs 14 g")
        // Every drink in a slot: standard drinks only.
        XCTAssertEqual(
            Format.alcoholHeaderLine(dayStandardDrinks: 1, listedCarbs: 0, listsDrinks: false, locale: locale),
            "1.0 standard drink")
        // Every drink in a slot, all 0%: no line.
        XCTAssertNil(
            Format.alcoholHeaderLine(dayStandardDrinks: 0, listedCarbs: 0, listsDrinks: false, locale: locale))
    }

    func testExerciseHeaderLineOnlyWhenALimitApplies() {
        let locale = Locale(identifier: "en_CA")
        XCTAssertEqual(
            Format.exerciseHeaderLine(logged: 200, counted: 100, locale: locale),
            "200 kcal logged · 100 kcal added to budget")
        XCTAssertNil(Format.exerciseHeaderLine(logged: 200, counted: 200, locale: locale))
        XCTAssertNil(Format.exerciseHeaderLine(logged: 0, counted: 0, locale: locale))
    }

    // MARK: - Weight

    private let march9 = LocalDate(year: 2026, month: 3, day: 9)
    private let april20 = LocalDate(year: 2026, month: 4, day: 20)

    private func point(_ date: LocalDate, _ value: Double) -> WeightPoint {
        WeightPoint(date: date, value: value, readingID: 1)
    }

    func testWeightAndBodyFatHaveOneDecimal() {
        XCTAssertEqual(Format.weight(82.4, locale: locale), "82.4 kg")
        XCTAssertEqual(Format.weight(80, locale: locale), "80.0 kg")
        XCTAssertEqual(Format.weight(82.45, locale: locale), "82.5 kg", "halves go up")
        XCTAssertEqual(Format.weight(79.96, locale: locale), "80.0 kg")
        XCTAssertEqual(Format.bodyFat(21.3, locale: locale), "21.3%")
        XCTAssertEqual(Format.bodyFat(21.25, locale: locale), "21.3%")
        XCTAssertEqual(Format.weight(82.4, locale: Locale(identifier: "de_DE")), "82,4 kg")
    }

    func testAWeighInShowsTheValuesItHas() {
        func reading(_ kind: WeightKind, _ value: Double) -> WeightReading {
            WeightReading(kind: kind, value: value, date: march9, takenAt: 0, utcOffset: 0, createdAt: 0)
        }
        let both = WeighIn(weight: reading(.weight, 82.45), bodyFat: reading(.bodyFat, 21.3))
        XCTAssertEqual(Format.weighIn(both, showsBodyFat: true, locale: locale), "82.5 kg, 21.3%")
        XCTAssertEqual(Format.weighIn(both, showsBodyFat: false, locale: locale), "82.5 kg")
        XCTAssertEqual(
            Format.weighIn(WeighIn(bodyFat: reading(.bodyFat, 21.3)), showsBodyFat: true, locale: locale), "21.3%")
    }

    func testHowFarTheGoalWeightIs() {
        func text(_ weight: Double, _ goal: Double) -> String { Format.toGoal(from: weight, goal: goal, locale: locale) }
        XCTAssertEqual(text(82.4, 75), "7.4 kg to lose")
        XCTAssertEqual(text(60, 63), "3.0 kg to gain")
        XCTAssertEqual(text(82.4, 82.4), "At your goal")
        XCTAssertEqual(text(76, 75), "At your goal")
        XCTAssertEqual(text(76.1, 75), "1.1 kg to lose")
        XCTAssertEqual(text(74, 75), "At your goal")
        XCTAssertEqual(text(73.9, 75), "1.1 kg to gain")
    }

    func testWeightChange() {
        XCTAssertEqual(
            Format.weightChange(-2.4, kind: .weight, from: point(march9, 82.4), today: april20, locale: locale),
            "-2.4 kg since Mar 9 (82.4 kg)")
        XCTAssertEqual(
            Format.weightChange(0.3, kind: .weight, from: point(march9, 82.4), today: april20, locale: locale),
            "+0.3 kg since Mar 9 (82.4 kg)")
        XCTAssertEqual(
            Format.weightChange(1.5, kind: .bodyFat, from: point(march9, 21.3), today: april20, locale: locale),
            "+1.5 points since Mar 9 (21.3%)")
        XCTAssertEqual(
            Format.weightChange(-1.5, kind: .bodyFat, from: point(march9, 21.3), today: april20, locale: locale),
            "-1.5 points since Mar 9 (21.3%)")
        XCTAssertEqual(
            Format.weightChange(0, kind: .weight, from: point(march9, 82.4), today: april20, locale: locale),
            "No change since Mar 9 (82.4 kg)")
        XCTAssertEqual(
            Format.weightChange(
                -2.4, kind: .weight, from: point(march9, 82.4), today: LocalDate(year: 2027, month: 1, day: 5),
                locale: locale),
            "-2.4 kg since Mar 9, 2026 (82.4 kg)")
    }

    func testSignedChange() {
        XCTAssertEqual(Format.signedChange(-2.4, locale: locale), "-2.4")
        XCTAssertEqual(Format.signedChange(1.5, locale: locale), "+1.5")
        XCTAssertEqual(Format.signedChange(0, locale: locale), "0.0")
        XCTAssertEqual(Format.signedChange(-0.04, locale: locale), "0.0", "never -0.0")
    }

    func testMonthDayAddsAnotherYear() {
        XCTAssertEqual(Format.monthDay(march9, today: april20, locale: locale), "Mar 9")
        XCTAssertEqual(
            Format.monthDay(march9, today: LocalDate(year: 2027, month: 1, day: 5), locale: locale), "Mar 9, 2026")
        XCTAssertEqual(
            Format.monthDay(LocalDate(year: 2027, month: 1, day: 1), today: march9, locale: locale), "Jan 1, 2027")
    }

    func testTimeIsInTheStoredOffset() {
        // 2026-03-09 11:05:00 UTC.
        let takenAt = 1_773_054_300.0
        func time(_ utcOffset: Int, _ locale: Locale) -> String {
            // iOS puts a narrow no-break space before "AM".
            Format.time(takenAt, utcOffset: utcOffset, locale: locale).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        XCTAssertEqual(time(0, locale), "11:05 AM")
        XCTAssertEqual(time(-4 * 3600, locale), "7:05 AM")
        XCTAssertEqual(time(5 * 3600 + 1800, locale), "4:35 PM")
        XCTAssertEqual(time(5 * 3600 + 1800, Locale(identifier: "de_DE")), "16:35")
    }
}
