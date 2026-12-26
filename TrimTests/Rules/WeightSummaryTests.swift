import XCTest
@testable import Trim

final class WeightSummaryTests: XCTestCase {
    private func day(_ month: Int, _ day: Int, year: Int = 2026) -> LocalDate {
        LocalDate(year: year, month: month, day: day)
    }

    /// Unix seconds at `hour` on `date`, in UTC.
    private func time(_ date: LocalDate, _ hour: Double) -> Double {
        let utc = Calendar.gregorian(timeZone: TimeZone(identifier: "UTC")!)
        return date.noon(in: utc)!.timeIntervalSince1970 + (hour - 12) * 3600
    }

    /// A reading at `hour` on `date`. `takenAt` replaces that time.
    private func reading(
        _ id: Int64, _ value: Double, _ date: LocalDate, hour: Double = 7, kind: WeightKind = .weight,
        takenAt: Double? = nil, createdAt: Double = 0, source: String? = nil
    ) -> WeightReading {
        WeightReading(
            id: id, kind: kind, value: value, date: date, takenAt: takenAt ?? time(date, hour), utcOffset: 0,
            createdAt: createdAt, healthUuid: source.map { "\($0)-\(id)" }, sourceId: source, sourceName: source)
    }

    private func weight(_ readings: [WeightReading], start: LocalDate? = nil) -> WeightSeries {
        WeightSummary.compute(readings: readings, start: start).weight
    }

    // MARK: - Daily points

    func testTheLatestReadingIsTheDaysPoint() {
        let readings = [
            reading(1, 82.9, day(3, 9), hour: 7), reading(2, 82.1, day(3, 9), hour: 20),
            reading(3, 21.3, day(3, 9), hour: 7, kind: .bodyFat),
        ]
        for order in [readings, readings.reversed()] {
            let summary = WeightSummary.compute(readings: order, start: nil)
            XCTAssertEqual(summary.weight.points, [WeightPoint(date: day(3, 9), value: 82.1, readingID: 2)])
            XCTAssertEqual(
                summary.bodyFat.points, [WeightPoint(date: day(3, 9), value: 21.3, readingID: 3)],
                "body fat only in the morning")
        }
    }

    func testReadingsAtOneTimeUseTheOneAddedLaterThenTheHigherID() {
        let date = day(3, 9)
        XCTAssertEqual(
            weight([reading(1, 80, date, createdAt: 20), reading(2, 81, date, createdAt: 10)]).latest?.readingID, 1)
        XCTAssertEqual(
            weight([reading(2, 81, date, createdAt: 10), reading(1, 80, date, createdAt: 10)]).latest?.readingID, 2)
    }

    func testPointsAreOldestFirst() {
        let series = weight([reading(1, 80, day(4, 20)), reading(2, 82, day(3, 9)), reading(3, 81, day(3, 14))])
        XCTAssertEqual(series.points.map(\.date), [day(3, 9), day(3, 14), day(4, 20)])
    }

    func testTheLatestPointIsOnTheLatestDay() {
        // Flying west: Mar 10 in Tokyo, then a later reading on Mar 9 in Vancouver.
        let tokyo = reading(1, 80, day(3, 10), takenAt: 1000)
        let vancouver = reading(2, 81, day(3, 9), takenAt: 2000)
        XCTAssertEqual(weight([tokyo, vancouver]).latest?.readingID, 1)
    }

    // MARK: - Change

    func testChangeFromTheClosestPointBeforeTheStart() throws {
        let series = weight(
            [reading(1, 82.4, day(3, 9)), reading(2, 82, day(3, 14)), reading(3, 80, day(4, 20))], start: day(3, 10))
        XCTAssertEqual(series.startPoint?.date, day(3, 9))
        XCTAssertEqual(try XCTUnwrap(series.change), -2.4, accuracy: 0.000001)
        XCTAssertEqual(series.window(.sinceStart, start: day(3, 10), today: day(4, 21)).firstDay, day(3, 9))
    }

    func testTheEarlierPointWinsATie() {
        let series = weight(
            [reading(1, 82.4, day(3, 8)), reading(2, 82, day(3, 12)), reading(3, 80, day(4, 20))], start: day(3, 10))
        XCTAssertEqual(series.startPoint?.date, day(3, 8))
    }

    func testChangeFromTheClosestPointAfterTheStart() throws {
        let series = weight(
            [reading(1, 83, day(3, 1)), reading(2, 82, day(3, 12)), reading(3, 82.5, day(4, 20))], start: day(3, 10))
        XCTAssertEqual(series.startPoint?.date, day(3, 12))
        XCTAssertEqual(try XCTUnwrap(series.change), 0.5, accuracy: 0.000001)
    }

    func testAPointOnTheStartingDateIsTheStartPoint() {
        let series = weight(
            [reading(1, 83, day(3, 9)), reading(2, 82, day(3, 10)), reading(3, 81, day(3, 11))], start: day(3, 10))
        XCTAssertEqual(series.startPoint?.date, day(3, 10))
    }

    func testChangeUsesTheRoundedValues() {
        let series = weight([reading(1, 80.04, day(3, 9)), reading(2, 79.96, day(3, 10))], start: day(3, 9))
        XCTAssertEqual(series.points.map(\.shown), [80, 80])
        XCTAssertEqual(series.change, 0)
    }

    func testWeightAndBodyFatHaveTheirOwnStartPoints() throws {
        let summary = WeightSummary.compute(
            readings: [
                reading(1, 82.4, day(3, 9)), reading(2, 80, day(4, 20)),
                reading(3, 21.3, day(3, 12), kind: .bodyFat), reading(4, 19.8, day(4, 18), kind: .bodyFat),
            ], start: day(3, 10))
        XCTAssertEqual(summary.weight.startPoint?.date, day(3, 9))
        XCTAssertEqual(summary.bodyFat.startPoint?.date, day(3, 12))
        XCTAssertEqual(try XCTUnwrap(summary.bodyFat.change), -1.5, accuracy: 0.000001)
    }

    func testNoChangeWithoutADateOrASecondPoint() {
        let one = [reading(1, 82.4, day(3, 9))]
        let noDate = weight(one + [reading(2, 80, day(4, 20))])
        XCTAssertNil(noDate.startPoint)
        XCTAssertNil(noDate.change)

        let single = weight(one, start: day(3, 10))
        XCTAssertEqual(single.startPoint, single.latest)
        XCTAssertNil(single.change)

        let empty = weight([], start: day(3, 10))
        XCTAssertEqual(empty.points, [])
        XCTAssertNil(empty.latest)
        XCTAssertNil(empty.startPoint)
        XCTAssertNil(empty.change)
    }

    // MARK: - Ranges

    func testStoredRangesKeepTheirText() {
        XCTAssertEqual(WeightRange.allCases.map(\.rawValue), ["1w", "2w", "1m", "3m", "start", "all"])
    }

    func testSinceStartNeedsAStartingDate() {
        for range in WeightRange.allCases {
            XCTAssertEqual(range.usable(hasStart: true), range)
            XCTAssertEqual(range.usable(hasStart: false), range == .sinceStart ? .month : range)
        }
        let window = weight([]).window(.sinceStart, start: nil, today: day(3, 31))
        XCTAssertEqual(window.firstDay, day(2, 28), "shows 1 month")
    }

    func testFirstDayOfEachRange() {
        let series = weight([reading(1, 82, day(1, 5)), reading(2, 80, day(3, 30))], start: day(3, 20))
        func firstDay(_ range: WeightRange) -> LocalDate {
            let window = series.window(range, start: day(3, 20), today: day(3, 31))
            XCTAssertEqual(window.lastDay, day(3, 31))
            return window.firstDay
        }
        XCTAssertEqual(firstDay(.week), day(3, 25))
        XCTAssertEqual(firstDay(.twoWeeks), day(3, 18))
        XCTAssertEqual(firstDay(.month), day(2, 28))
        XCTAssertEqual(firstDay(.threeMonths), day(12, 31, year: 2025))
        XCTAssertEqual(firstDay(.sinceStart), day(3, 20), "the start point, Mar 30, is later")
        XCTAssertEqual(firstDay(.all), day(1, 5))
    }

    func testARangeIncludesItsFirstDayAndToday() {
        let series = weight([
            reading(1, 82, day(3, 24)), reading(2, 81, day(3, 25)), reading(3, 80, day(3, 31)),
        ])
        XCTAssertEqual(series.window(.week, start: nil, today: day(3, 31)).points.map(\.readingID), [2, 3])
    }

    func testTheChangeOverARangeIsFromItsFirstPointToItsLast() throws {
        let series = weight(
            [
                reading(1, 84, day(1, 5)), reading(2, 82.4, day(3, 9)), reading(3, 81.04, day(3, 27)),
                reading(4, 80.96, day(3, 28)), reading(5, 81.5, day(3, 30)),
            ], start: day(3, 10))
        func change(_ range: WeightRange) throws -> Double {
            try XCTUnwrap(series.window(range, start: day(3, 10), today: day(3, 31)).change, range.rawValue)
        }
        XCTAssertEqual(try change(.week), 0.5, accuracy: 0.000001)
        XCTAssertEqual(try change(.month), -0.9, accuracy: 0.000001)
        XCTAssertEqual(try change(.all), -2.5, accuracy: 0.000001)
        XCTAssertEqual(try change(.sinceStart), try XCTUnwrap(series.change), "the same as the headline's")
    }

    func testTheChangeOverARangeUsesTheRoundedValues() {
        let series = weight([reading(1, 80.04, day(3, 30)), reading(2, 79.96, day(3, 31))])
        XCTAssertEqual(series.window(.week, start: nil, today: day(3, 31)).change, 0)
    }

    func testNoChangeOverARangeWithoutTwoPoints() {
        let series = weight([reading(1, 82, day(3, 1)), reading(2, 80, day(3, 31))])
        XCTAssertNil(series.window(.week, start: nil, today: day(3, 31)).change, "one point")
        XCTAssertNil(weight([]).window(.week, start: nil, today: day(3, 31)).change, "none")
    }

    func testAReadingDatedTomorrowIsLeftOutOfTheGraphOnly() {
        let series = weight([reading(1, 82, day(3, 30)), reading(2, 80, day(4, 1))], start: day(3, 30))
        for range in WeightRange.allCases {
            let window = series.window(range, start: day(3, 30), today: day(3, 31))
            XCTAssertEqual(window.points.map(\.readingID), [1], range.rawValue)
            XCTAssertEqual(window.lastDay, day(3, 31), range.rawValue)
        }
        XCTAssertEqual(series.latest?.readingID, 2)
        XCTAssertEqual(series.change, -2)
    }

    func testAFirstDayAfterTodayGivesTodayAlone() {
        let today = day(3, 31), tomorrow = day(4, 1)
        let alone = WeightWindow(points: [], firstDay: today, lastDay: today)
        XCTAssertEqual(weight([], start: tomorrow).window(.sinceStart, start: tomorrow, today: today), alone)
        XCTAssertEqual(weight([reading(1, 80, tomorrow)]).window(.all, start: nil, today: today), alone)
    }

    func testAllTimeWithoutReadingsIsToday() {
        let today = day(3, 31)
        XCTAssertEqual(
            weight([]).window(.all, start: nil, today: today),
            WeightWindow(points: [], firstDay: today, lastDay: today))
    }

    // MARK: - Scale

    private func assertScale(
        _ values: [Double], _ low: Double, _ high: Double, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let scale = try XCTUnwrap(WeightSummary.scale(for: values), file: file, line: line)
        XCTAssertEqual(scale.lowerBound, low, accuracy: 0.000001, file: file, line: line)
        XCTAssertEqual(scale.upperBound, high, accuracy: 0.000001, file: file, line: line)
    }

    func testScale() throws {
        XCTAssertNil(WeightSummary.scale(for: []))
        try assertScale([80, 80], 78.8, 81.2)
        try assertScale([80], 78.8, 81.2)
        try assertScale([80, 80.2], 78.9, 81.3)
        try assertScale([85, 80, 82], 79.5, 85.5)
        try assertScale([1, 1], 0, 2.2)
    }

    // MARK: - Values

    func testLimits() {
        for (kind, low, high) in [(WeightKind.weight, 20.0, 350.0), (.bodyFat, 1, 75)] {
            XCTAssertTrue(kind.isValid(low))
            XCTAssertTrue(kind.isValid(high))
            XCTAssertFalse(kind.isValid(low - 0.01))
            XCTAssertFalse(kind.isValid(high + 0.01))
            XCTAssertFalse(kind.isValid(.nan))
            XCTAssertFalse(kind.isValid(.infinity))
        }
    }

    func testRoundingGoesHalfAwayFromZero() {
        XCTAssertEqual(WeightKind.rounded(82.45), 82.5)
        XCTAssertEqual(WeightKind.rounded(82.35), 82.4)
        XCTAssertEqual(WeightKind.rounded(82.44), 82.4)
        XCTAssertEqual(WeightKind.rounded(-0.25), -0.3)
    }

    func testAHealthReadingBelongsToTheDayWhereItWasTaken() throws {
        // 2026-03-09 23:30 UTC: already Mar 10 in Tokyo.
        var health = HealthReading(
            id: UUID(), kind: .weight, value: 80, sourceID: "scale", sourceName: "Scale",
            takenAt: Date(timeIntervalSince1970: time(day(3, 9), 23.5)), timeZone: TimeZone(identifier: "Asia/Tokyo"))
        XCTAssertEqual(health.date, day(3, 10))
        XCTAssertEqual(health.utcOffset, 9 * 3600)

        // The offset is the one on that day: daylight saving time began on Mar 8.
        health.timeZone = TimeZone(identifier: "America/Toronto")
        XCTAssertEqual(health.date, day(3, 9))
        XCTAssertEqual(health.utcOffset, -4 * 3600)

        health.timeZone = nil
        XCTAssertEqual(health.date, .today(now: health.takenAt), "the phone's time zone")
        XCTAssertEqual(health.utcOffset, TimeZone.current.secondsFromGMT(for: health.takenAt))
    }

    // MARK: - Weigh-ins

    /// Each line's row IDs, a weight first and nil for a missing one.
    private func lines(_ readings: [WeightReading]) -> [[Int64?]] {
        let lines = WeighIn.group(readings).map { [$0.weight?.id, $0.bodyFat?.id] }
        XCTAssertEqual(WeighIn.group(readings.reversed()).map { [$0.weight?.id, $0.bodyFat?.id] }, lines, "any order")
        return lines
    }

    private func at(_ seconds: Double, _ id: Int64, _ kind: WeightKind, _ source: String? = "scale") -> WeightReading {
        reading(id, kind == .weight ? 80 : 20, day(3, 9), kind: kind, takenAt: 1000 + seconds, source: source)
    }

    func testAWeightAndBodyFatFromOneSourceAreOneLine() {
        XCTAssertEqual(lines([at(0, 1, .weight), at(0, 2, .bodyFat)]), [[1, 2]])
        XCTAssertEqual(lines([at(0, 1, .weight), at(0.5, 2, .bodyFat)]), [[1, 2]])
        XCTAssertEqual(lines([at(0, 1, .weight), at(1, 2, .bodyFat)]), [[nil, 2], [1, nil]], "a second apart")
        XCTAssertEqual(lines([at(0, 1, .weight)]), [[1, nil]])
        XCTAssertEqual(lines([at(0, 2, .bodyFat)]), [[nil, 2]])
    }

    func testDifferentSourcesAreNotJoined() {
        XCTAssertEqual(lines([at(0, 1, .weight, "a"), at(0, 2, .bodyFat, "b")]), [[1, nil], [nil, 2]])
        XCTAssertEqual(
            lines([at(0, 1, .weight, "a"), at(0, 2, .weight, "b"), at(0, 3, .bodyFat, "a"), at(0, 4, .bodyFat, "b")]),
            [[1, 3], [2, 4]])
    }

    func testTypedReadingsJoinOnlyWithEachOther() {
        XCTAssertEqual(lines([at(0, 1, .weight, nil), at(0, 2, .bodyFat, nil)]), [[1, 2]])
        XCTAssertEqual(lines([at(0, 1, .weight, nil), at(0, 2, .bodyFat, "scale")]), [[1, nil], [nil, 2]])
    }

    func testASecondReadingOfOneKindIsItsOwnLine() {
        XCTAssertEqual(lines([at(0, 1, .weight), at(0, 2, .weight), at(0, 3, .bodyFat)]), [[1, 3], [2, nil]])
        XCTAssertEqual(lines([at(0.4, 1, .weight), at(0.2, 2, .bodyFat), at(0, 3, .bodyFat)]), [[1, 2], [nil, 3]])
    }

    func testLinesAreNewestFirstByTheTimeShown() {
        XCTAssertEqual(
            lines([at(0, 1, .weight), at(60, 2, .weight), at(60, 3, .bodyFat), at(120, 4, .bodyFat)]),
            [[nil, 4], [2, 3], [1, nil]])
        // The first line's body fat is the newest reading, but its weight,
        // whose time it shows, is older than the other source's.
        XCTAssertEqual(
            lines([at(0, 1, .weight, "a"), at(0.9, 2, .bodyFat, "a"), at(0.5, 3, .weight, "b")]), [[3, nil], [1, 2]])
    }

    func testALineTakesItsTimeDayAndSourceFromTheWeight() throws {
        // Taken either side of midnight.
        var weight = at(0, 1, .weight)
        weight.sourceName = "Scale"
        var bodyFat = at(0.5, 2, .bodyFat)
        bodyFat.date = day(3, 10)
        bodyFat.utcOffset = 3600

        let both = try XCTUnwrap(WeighIn.group([bodyFat, weight]).first)
        XCTAssertEqual(both.takenAt, weight.takenAt)
        XCTAssertEqual(both.date, day(3, 9))
        XCTAssertEqual(both.utcOffset, 0)
        XCTAssertEqual(both.sourceId, "scale")
        XCTAssertEqual(both.sourceName, "Scale")

        let bodyFatOnly = try XCTUnwrap(WeighIn.group([bodyFat]).first)
        XCTAssertEqual(bodyFatOnly.takenAt, bodyFat.takenAt)
        XCTAssertEqual(bodyFatOnly.date, day(3, 10))
        XCTAssertEqual(bodyFatOnly.utcOffset, 3600)
    }

    func testDeletedReadingsAreJoinedTheSameWay() throws {
        func deleted(_ id: String, _ kind: WeightKind, _ seconds: Double, _ source: String) -> DeletedReading {
            DeletedReading(
                healthUuid: id, kind: kind, date: day(3, 9), sourceId: source, sourceName: source.uppercased(),
                takenAt: 1000 + seconds, utcOffset: 0)
        }
        let lines = DeletedWeighIn.group([
            deleted("W", .weight, 0, "scale"), deleted("F", .bodyFat, 0.5, "scale"),
            deleted("X", .weight, 60, "scale"), deleted("Y", .bodyFat, 0, "other"),
        ])
        XCTAssertEqual(lines.map { [$0.weight?.id, $0.bodyFat?.id] }, [["X", nil], ["W", "F"], [nil, "Y"]])
        let pair = try XCTUnwrap(lines.dropFirst().first)
        XCTAssertEqual(pair.takenAt, 1000, "the weight's")
        XCTAssertEqual(pair.date, day(3, 9))
        XCTAssertEqual(pair.utcOffset, 0)
        XCTAssertEqual(pair.sourceId, "scale")
        XCTAssertEqual(pair.sourceName, "SCALE")
    }
}
