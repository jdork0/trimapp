import XCTest
@testable import Trim

final class LocalDateTests: XCTestCase {
    private let toronto = Calendar.gregorian(timeZone: TimeZone(identifier: "America/Toronto")!)

    func testAddingDaysAcrossSpringForward() {
        // Clocks go forward at 02:00 on 2026-03-08 in Toronto.
        let saturday = LocalDate(year: 2026, month: 3, day: 7)
        XCTAssertEqual(saturday.adding(days: 1, calendar: toronto), LocalDate(year: 2026, month: 3, day: 8))
        XCTAssertEqual(saturday.adding(days: 2, calendar: toronto), LocalDate(year: 2026, month: 3, day: 9))
        XCTAssertEqual(LocalDate(year: 2026, month: 3, day: 9).adding(days: -2, calendar: toronto), saturday)
    }

    func testAddingDaysAcrossFallBack() {
        // Clocks go back at 02:00 on 2026-11-01 in Toronto.
        let saturday = LocalDate(year: 2026, month: 10, day: 31)
        XCTAssertEqual(saturday.adding(days: 1, calendar: toronto), LocalDate(year: 2026, month: 11, day: 1))
        XCTAssertEqual(saturday.adding(days: 2, calendar: toronto), LocalDate(year: 2026, month: 11, day: 2))
        XCTAssertEqual(LocalDate(year: 2026, month: 11, day: 2).adding(days: -2, calendar: toronto), saturday)
    }

    func testAddingDaysAcrossYearEnd() {
        let newYearsEve = LocalDate(year: 2026, month: 12, day: 31)
        XCTAssertEqual(newYearsEve.adding(days: 1, calendar: toronto), LocalDate(year: 2027, month: 1, day: 1))
        XCTAssertEqual(LocalDate(year: 2027, month: 1, day: 1).adding(days: -1, calendar: toronto), newYearsEve)
        XCTAssertEqual(newYearsEve.adding(days: -365, calendar: toronto), LocalDate(year: 2025, month: 12, day: 31))
    }

    func testAddingMonthsAcrossYearEnd() {
        let january = LocalDate(year: 2027, month: 1, day: 15)
        XCTAssertEqual(january.adding(months: -1), LocalDate(year: 2026, month: 12, day: 15))
        XCTAssertEqual(january.adding(months: -3), LocalDate(year: 2026, month: 10, day: 15))
        XCTAssertEqual(LocalDate(year: 2026, month: 12, day: 15).adding(months: 1), january)
        XCTAssertEqual(january.adding(months: 0), january)
    }

    func testAddingMonthsGivesTheLastDayOfAShorterMonth() {
        let march = LocalDate(year: 2026, month: 3, day: 31)
        XCTAssertEqual(march.adding(months: -1), LocalDate(year: 2026, month: 2, day: 28))
        XCTAssertEqual(LocalDate(year: 2026, month: 1, day: 30).adding(months: 1), LocalDate(year: 2026, month: 2, day: 28))
        XCTAssertEqual(LocalDate(year: 2028, month: 3, day: 31).adding(months: -1), LocalDate(year: 2028, month: 2, day: 29))
        XCTAssertEqual(march.adding(months: 1), LocalDate(year: 2026, month: 4, day: 30))
    }

    func testDaysBetweenAcrossDaylightSavingChanges() {
        // Clocks go forward on 2026-03-08 and back on 2026-11-01 in Toronto.
        let beforeSpring = LocalDate(year: 2026, month: 3, day: 7)
        XCTAssertEqual(beforeSpring.days(to: LocalDate(year: 2026, month: 3, day: 9)), 2)
        XCTAssertEqual(LocalDate(year: 2026, month: 3, day: 9).days(to: beforeSpring), -2)
        XCTAssertEqual(LocalDate(year: 2026, month: 10, day: 31).days(to: LocalDate(year: 2026, month: 11, day: 2)), 2)
        XCTAssertEqual(beforeSpring.days(to: LocalDate(year: 2026, month: 11, day: 2)), 240)
        XCTAssertEqual(beforeSpring.days(to: beforeSpring), 0)
    }

    func testWeekday() {
        XCTAssertEqual(LocalDate(year: 2026, month: 12, day: 13).weekday, 1, "Sunday")
        XCTAssertEqual(LocalDate(year: 2026, month: 12, day: 12).weekday, 7, "Saturday")
        XCTAssertEqual(LocalDate(year: 2026, month: 12, day: 31).weekday, 5, "Thursday")
        XCTAssertEqual(LocalDate(year: 2027, month: 1, day: 1).weekday, 6, "Friday")
    }

    func testTodayJustAfterMidnight() throws {
        let halfPastMidnight = try XCTUnwrap(toronto.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 0, minute: 30)))
        XCTAssertEqual(LocalDate.today(calendar: toronto, now: halfPastMidnight), LocalDate(year: 2026, month: 12, day: 8))

        // The same moment is still 2026-12-07 in Vancouver.
        let vancouver = Calendar.gregorian(timeZone: TimeZone(identifier: "America/Vancouver")!)
        XCTAssertEqual(LocalDate.today(calendar: vancouver, now: halfPastMidnight), LocalDate(year: 2026, month: 12, day: 7))
    }

    func testTodayIsGregorianWhateverThePhoneCalendar() throws {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = toronto.timeZone
        let noon = try XCTUnwrap(toronto.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12)))
        XCTAssertEqual(LocalDate.today(calendar: japanese, now: noon), LocalDate(year: 2026, month: 12, day: 7))
    }

    func testISORoundTrip() {
        let date = LocalDate(year: 2026, month: 3, day: 9)
        XCTAssertEqual(date.iso, "2026-03-09")
        XCTAssertEqual(LocalDate(iso: "2026-03-09"), date)
        XCTAssertEqual(LocalDate(iso: date.iso), date)
    }

    func testISORejectsBadText() {
        XCTAssertNil(LocalDate(iso: "2026-02-30"))
        XCTAssertNil(LocalDate(iso: "2026-3-9"))
        XCTAssertNil(LocalDate(iso: "20260309"))
        XCTAssertNil(LocalDate(iso: ""))
        XCTAssertEqual(LocalDate(iso: "2028-02-29"), LocalDate(year: 2028, month: 2, day: 29))
    }

    func testOrdering() {
        XCTAssertLessThan(LocalDate(year: 2026, month: 12, day: 31), LocalDate(year: 2027, month: 1, day: 1))
        XCTAssertLessThan(LocalDate(year: 2026, month: 2, day: 28), LocalDate(year: 2026, month: 3, day: 1))
    }
}
