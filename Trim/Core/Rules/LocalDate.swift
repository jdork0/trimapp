import Foundation

/// A calendar day with no time and no time zone, stored as `YYYY-MM-DD`.
///
/// Only `today` reads the clock. Day arithmetic goes through a date at noon,
/// never through 86,400-second steps, so daylight-saving changes can't move a
/// day. The `DatabaseValueConvertible` conformance is in `Migrations.swift`,
/// so this file stays free of GRDB.
struct LocalDate: Comparable, Hashable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses `YYYY-MM-DD`. Returns nil for any other text or a day that
    /// doesn't exist, such as 2026-02-30.
    init?(iso: String) {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        let candidate = LocalDate(year: year, month: month, day: day)
        guard let noon = candidate.noon(in: .gregorianUTC),
              LocalDate(date: noon, calendar: .gregorianUTC) == candidate
        else { return nil }
        self = candidate
    }

    var iso: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// The day `now` falls on, in `calendar`'s time zone. The year, month and
    /// day are always Gregorian, whatever calendar the phone is set to.
    static func today(calendar: Calendar = .current, now: Date = .now) -> LocalDate {
        LocalDate(date: now, calendar: .gregorian(timeZone: calendar.timeZone))
    }

    func adding(days: Int, calendar: Calendar = .current) -> LocalDate {
        let gregorian = Calendar.gregorian(timeZone: calendar.timeZone)
        guard let noon = noon(in: gregorian),
              let moved = gregorian.date(byAdding: .day, value: days, to: noon)
        else { preconditionFailure("LocalDate \(iso) can't be converted to a date") }
        return LocalDate(date: moved, calendar: gregorian)
    }

    /// The same day `months` later, or that month's last day when it is
    /// shorter: 2026-03-31 less one month is 2026-02-28. Worked out in UTC, so
    /// daylight-saving changes can't move it.
    func adding(months: Int) -> LocalDate {
        guard let noon = noon(in: .gregorianUTC),
              let moved = Calendar.gregorianUTC.date(byAdding: .month, value: months, to: noon)
        else { preconditionFailure("LocalDate \(iso) can't be converted to a date") }
        return LocalDate(date: moved, calendar: .gregorianUTC)
    }

    /// The number of days from this day to `other`, negative when `other` is
    /// earlier. Worked out in UTC, as in `adding(months:)`.
    func days(to other: LocalDate) -> Int {
        guard let noon = noon(in: .gregorianUTC), let otherNoon = other.noon(in: .gregorianUTC),
              let days = Calendar.gregorianUTC.dateComponents([.day], from: noon, to: otherNoon).day
        else { preconditionFailure("LocalDate \(iso) or \(other.iso) can't be converted to a date") }
        return days
    }

    /// The Gregorian weekday, 1 = Sunday … 7 = Saturday. Worked out in UTC,
    /// so neither the phone's calendar nor its time zone can change it.
    var weekday: Int {
        guard let noon = noon(in: .gregorianUTC)
        else { preconditionFailure("LocalDate \(iso) can't be converted to a date") }
        return Calendar.gregorianUTC.component(.weekday, from: noon)
    }

    /// Noon on this day in `calendar`'s time zone.
    func noon(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    func displayString(
        style: Date.FormatStyle.DateStyle = .abbreviated,
        calendar: Calendar = .current
    ) -> String {
        guard let noon = noon(in: .gregorian(timeZone: calendar.timeZone)) else { return iso }
        var format = Date.FormatStyle(date: style, time: .omitted)
        format.timeZone = calendar.timeZone
        return noon.formatted(format)
    }

    static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private init(date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }
}

extension LocalDate: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = LocalDate(iso: text) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Not a YYYY-MM-DD date: \(text)")
        }
        self = value
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(iso)
    }
}

extension Calendar {
    static func gregorian(timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    fileprivate static let gregorianUTC = Calendar.gregorian(timeZone: TimeZone(identifier: "UTC")!)
}
