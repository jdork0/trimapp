import XCTest
@testable import Trim

/// The expected values are worked out by hand from the published equations.
final class CalorieSuggestionTests: XCTestCase {
    private let year = 2026
    private let date = LocalDate(year: 2026, month: 12, day: 21)

    /// A sedentary man of 40, 180 cm tall, with a goal of 75 kg.
    private var man: AppSettings {
        var settings = AppSettings.defaults
        settings.goalWeight = 75
        settings.sex = .male
        settings.birthYear = 1986
        settings.heightCm = 180
        settings.activityLevel = .sedentary
        return settings
    }

    /// A sedentary woman of 40, 165 cm tall, with a goal of 60 kg.
    private var woman: AppSettings {
        var settings = man
        settings.goalWeight = 60
        settings.sex = .female
        settings.heightCm = 165
        return settings
    }

    private func compute(
        _ settings: AppSettings, weight: Double? = 85, bodyFat: Double? = nil, bodyFatDaysAgo: Int = 0
    ) -> Result<CalorieSuggestion, CalorieSuggestion.Unavailable> {
        CalorieSuggestion.compute(
            settings: settings, weight: weight.map { WeightPoint(date: date, value: $0) },
            bodyFat: bodyFat.map { WeightPoint(date: date.adding(days: -bodyFatDaysAgo), value: $0) }, year: year)
    }

    private func reason(_ settings: AppSettings, weight: Double? = 85) -> CalorieSuggestion.Unavailable? {
        if case .failure(let reason) = compute(settings, weight: weight) { reason } else { nil }
    }

    /// Saved in the database and in exports: changing one would lose people's
    /// settings.
    func testStoredValuesKeepTheirText() {
        XCTAssertEqual(Sex.allCases.map(\.rawValue), ["male", "female"])
        XCTAssertEqual(
            ActivityLevel.allCases.map(\.rawValue), ["sedentary", "light", "moderate", "very_active", "extra_active"])
        XCTAssertEqual(WeightPace.allCases.map(\.rawValue), ["0", "0.25", "0.5", "0.75"])
    }

    // MARK: Equations

    func testMifflinStJeorForAMan() throws {
        let suggestion = try compute(man).get()
        XCTAssertEqual(suggestion.method, .mifflinStJeor)
        XCTAssertEqual(suggestion.restingKcal, 1780, accuracy: 0.001)
        XCTAssertEqual(suggestion.maintenanceKcal, 2136, accuracy: 0.001)
        XCTAssertEqual(suggestion.direction, .lose)
        XCTAssertEqual(suggestion.pace, .half)
        XCTAssertEqual(suggestion.kcal, 1590)
        XCTAssertFalse(suggestion.isMinimum)
        XCTAssertFalse(suggestion.bodyFatMissing)
    }

    func testMifflinStJeorForAWomanStopsAtTheMinimum() throws {
        let suggestion = try compute(woman, weight: 70).get()
        XCTAssertEqual(suggestion.restingKcal, 1370.25, accuracy: 0.001)
        XCTAssertEqual(suggestion.maintenanceKcal, 1644.3, accuracy: 0.001)
        XCTAssertEqual(suggestion.kcal, 1200, "1,644.3 - 550 is below it")
        XCTAssertTrue(suggestion.isMinimum)
    }

    func testAMansMinimum() throws {
        var settings = man
        settings.weightPace = .threeQuarters
        let suggestion = try compute(settings).get()
        XCTAssertEqual(suggestion.kcal, 1500, "2,136 - 825 is below it")
        XCTAssertTrue(suggestion.isMinimum)
    }

    func testActivityFactors() throws {
        let expected: [(ActivityLevel, Double)] = [
            (.sedentary, 2136), (.light, 2447.5), (.moderate, 2759), (.veryActive, 3070.5), (.extraActive, 3382),
        ]
        XCTAssertEqual(expected.map(\.0), ActivityLevel.allCases)
        for (level, kcal) in expected {
            var settings = man
            settings.activityLevel = level
            XCTAssertEqual(try compute(settings).get().maintenanceKcal, kcal, accuracy: 0.001)
        }
    }

    // MARK: Body fat

    private var manWithBodyFat: AppSettings {
        var settings = man
        settings.bodyFatEnabled = true
        settings.suggestWithBodyFat = true
        return settings
    }

    func testBodyFatUsesLeanMass() throws {
        let suggestion = try compute(manWithBodyFat, bodyFat: 22).get()
        XCTAssertEqual(suggestion.method, .cunningham(bodyFat: 22))
        XCTAssertEqual(suggestion.restingKcal, 1802.08, accuracy: 0.001)
        XCTAssertEqual(suggestion.maintenanceKcal, 2162.496, accuracy: 0.001)
        XCTAssertEqual(suggestion.kcal, 1610)
    }

    /// Off, or left on while body fat is hidden, it doesn't count.
    func testBodyFatNeedsBothSwitches() throws {
        for (shown, used) in [(false, false), (false, true), (true, false), (true, true)] {
            var settings = man
            settings.bodyFatEnabled = shown
            settings.suggestWithBodyFat = used
            XCTAssertEqual(settings.usesCunningham, shown && used)
        }
        for (shown, used) in [(false, true), (true, false)] {
            var settings = man
            settings.bodyFatEnabled = shown
            settings.suggestWithBodyFat = used
            let suggestion = try compute(settings, bodyFat: 22).get()
            XCTAssertEqual(suggestion.method, .mifflinStJeor)
            XCTAssertFalse(suggestion.bodyFatMissing)
        }
    }

    func testBodyFatMustBeWithin30DaysOfTheWeight() throws {
        for days in [30, -30] {
            XCTAssertEqual(
                try compute(manWithBodyFat, bodyFat: 22, bodyFatDaysAgo: days).get().method, .cunningham(bodyFat: 22))
        }
        for suggestion in [
            try compute(manWithBodyFat, bodyFat: 22, bodyFatDaysAgo: 31).get(), try compute(manWithBodyFat).get(),
        ] {
            XCTAssertEqual(suggestion.method, .mifflinStJeor)
            XCTAssertTrue(suggestion.bodyFatMissing)
        }
    }

    // MARK: Direction and pace

    func testPacesWhenLosing() throws {
        var settings = man
        settings.activityLevel = .moderate
        for (pace, kcal) in [(WeightPace.quarter, 2480.0), (.half, 2210), (.threeQuarters, 1930)] {
            settings.weightPace = pace
            XCTAssertEqual(try compute(settings).get().kcal, kcal)
        }
    }

    func testGainingIsAtMostHalfAKiloAWeek() throws {
        var settings = man
        settings.goalWeight = 95
        for (pace, used, kcal) in [
            (WeightPace.quarter, WeightPace.quarter, 2410.0), (.half, .half, 2690), (.threeQuarters, .half, 2690),
        ] {
            settings.weightPace = pace
            let suggestion = try compute(settings).get()
            XCTAssertEqual(suggestion.direction, .gain)
            XCTAssertEqual(suggestion.pace, used)
            XCTAssertEqual(suggestion.kcal, kcal)
        }
    }

    func testWithinAKiloOfTheGoalIsMaintenance() throws {
        var settings = man
        for goal in [84.0, 85, 86] {
            settings.goalWeight = goal
            let suggestion = try compute(settings).get()
            XCTAssertEqual(suggestion.direction, .maintain)
            XCTAssertNil(suggestion.pace)
            XCTAssertEqual(suggestion.kcal, 2140)
        }
        settings.goalWeight = 83.9
        XCTAssertEqual(try compute(settings).get().direction, .lose)
        settings.goalWeight = 86.1
        XCTAssertEqual(try compute(settings).get().direction, .gain)
    }

    /// Compared as shown, so the page and the Weight tab agree: 86.04 shows as
    /// 86.0, 1 kg from 85.
    func testDirectionUsesShownValues() {
        XCTAssertEqual(WeightDirection(from: 86.04, to: 85), .maintain)
        XCTAssertEqual(WeightDirection(from: 86.05, to: 85), .lose)
    }

    // MARK: Maintain weight

    /// With no goal weight, one to lose, to gain, and an underweight one.
    func testMaintainingIgnoresTheGoalWeight() throws {
        var settings = man
        settings.weightPace = .maintain
        for goal in [nil, 75, 95, 40] as [Double?] {
            settings.goalWeight = goal
            let suggestion = try compute(settings).get()
            XCTAssertEqual(suggestion.direction, .maintain)
            XCTAssertNil(suggestion.pace)
            XCTAssertFalse(suggestion.isMinimum)
            XCTAssertEqual(suggestion.kcal, 2140)
        }
    }

    func testMaintainingHasNoMinimum() throws {
        var settings = woman
        settings.birthYear = year - 60
        settings.heightCm = 150
        settings.goalWeight = 45
        settings.weightPace = .maintain
        XCTAssertEqual(try compute(settings, weight: 50).get().kcal, 1170)
    }

    func testMaintainingStillNeedsAReadingDetailsAndAge() {
        var settings = man
        settings.weightPace = .maintain
        settings.goalWeight = nil
        XCTAssertEqual(reason(settings, weight: nil), .noReading)
        settings.birthYear = year - 18
        XCTAssertEqual(reason(settings), .tooYoung)
        settings.heightCm = nil
        XCTAssertEqual(reason(settings), .missingDetails)
    }

    func testMaintainIsOfferedInEveryDirection() {
        for direction in [WeightDirection.lose, .maintain, .gain] {
            XCTAssertEqual(direction.paces.first, .maintain)
            XCTAssertEqual(direction.usable(.maintain), .maintain)
        }
        XCTAssertEqual(WeightDirection.gain.paces, [.maintain, .quarter, .half])
    }

    // MARK: No suggestion

    func testMissingValues() {
        var settings = man
        settings.goalWeight = nil
        XCTAssertEqual(reason(settings), .noGoalWeight)
        XCTAssertEqual(reason(man, weight: nil), .noReading)
        for clear: (inout AppSettings) -> Void in [
            { $0.sex = nil }, { $0.birthYear = nil }, { $0.heightCm = nil }, { $0.activityLevel = nil },
        ] {
            settings = man
            clear(&settings)
            XCTAssertEqual(reason(settings), .missingDetails)
        }
    }

    func testAges() throws {
        var settings = man
        settings.birthYear = year - 18
        XCTAssertEqual(reason(settings), .tooYoung)
        for age in [19, 79] {
            settings.birthYear = year - age
            XCTAssertNoThrow(try compute(settings).get(), "\(age)")
        }
    }

    /// At 200 cm, a BMI of 18.5 is 74 kg.
    func testNoDeficitTowardsAnUnderweightGoal() throws {
        var settings = man
        settings.heightCm = 200
        settings.goalWeight = 73.9
        XCTAssertEqual(reason(settings), .goalUnderweight)
        XCTAssertEqual(try compute(settings, weight: 60).get().direction, .gain, "towards it from below is fine")
        settings.goalWeight = 74
        XCTAssertNoThrow(try compute(settings).get())
    }

    /// A woman of 60 at 150 cm and 50 kg: 976.5 × 1.2 = 1,171.8.
    func testNoDeficitBelowTheMinimum() throws {
        var settings = woman
        settings.birthYear = year - 60
        settings.heightCm = 150
        settings.goalWeight = 45
        XCTAssertEqual(reason(settings, weight: 50), .maintenanceTooLow(minimum: 1200))
        settings.goalWeight = 50
        XCTAssertEqual(try compute(settings, weight: 50).get().kcal, 1170, "maintaining has no minimum")
    }
}
