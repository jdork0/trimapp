import Foundation

/// How far back the Weight tab's charts go. The raw values are stored, so they
/// must not change.
enum WeightRange: String, CaseIterable, Sendable {
    case week = "1w"
    case twoWeeks = "2w"
    case month = "1m"
    case threeMonths = "3m"
    case sinceStart = "start"
    case all

    /// The range to show: 1 month in place of "since start" when there is no
    /// starting date.
    func usable(hasStart: Bool) -> WeightRange {
        self == .sinceStart && !hasStart ? .month : self
    }
}

/// One day on a chart.
struct WeightPoint: Hashable, Sendable {
    var date: LocalDate
    /// Not rounded. Screens show `shown`.
    var value: Double
    /// The reading the value comes from, marked in the list.
    var readingID: Int64?

    /// The value to one decimal, as every screen shows it.
    var shown: Double { WeightKind.rounded(value) }

    /// `later` minus this point, as shown: 80.04 to 79.96 is 0, because both
    /// show as 80.0.
    func change(to later: WeightPoint) -> Double {
        // Rounded again because 80.0 - 82.4 isn't exactly -2.4.
        WeightKind.rounded(later.shown - shown)
    }
}

/// The part of a series that a chart shows.
struct WeightWindow: Hashable, Sendable {
    var points: [WeightPoint]
    /// Never after `lastDay`.
    var firstDay: LocalDate
    /// Today.
    var lastDay: LocalDate

    /// The change from the first point shown to the last. Nil with fewer than
    /// two points.
    var change: Double? {
        guard points.count > 1, let first = points.first, let last = points.last else { return nil }
        return first.change(to: last)
    }
}

/// One point per day for weight or body fat, and the change since the starting
/// date.
struct WeightSeries: Hashable, Sendable {
    /// Every daily point, oldest first.
    var points: [WeightPoint]
    /// The point closest to the starting date. Nil without a date or points.
    var startPoint: WeightPoint?

    /// The point on the latest day. After travel, a reading taken later can
    /// belong to an earlier day; it doesn't replace this one.
    var latest: WeightPoint? { points.last }

    /// The change from the start point to the latest. Nil without a starting
    /// date, or when the start point is also the latest.
    var change: Double? {
        guard let startPoint, let latest, startPoint != latest else { return nil }
        return startPoint.change(to: latest)
    }

    /// `readings` are all of one kind, in any order.
    init(readings: [WeightReading], start: LocalDate?) {
        points = Dictionary(grouping: readings, by: \.date)
            .compactMap { date, readings in
                readings.max(by: Self.isEarlier).map {
                    WeightPoint(date: date, value: $0.value, readingID: $0.id)
                }
            }
            .sorted { $0.date < $1.date }
        startPoint = start.flatMap { [points] in Self.closest(to: $0, in: points) }
    }

    /// The points from the range's first day to today.
    func window(_ range: WeightRange, start: LocalDate?, today: LocalDate) -> WeightWindow {
        let first = min(firstDay(of: range, start: start, today: today), today)
        return WeightWindow(
            points: points.filter { $0.date >= first && $0.date <= today }, firstDay: first, lastDay: today)
    }

    /// Can be after today: a starting date set before flying west, or an only
    /// reading dated tomorrow.
    private func firstDay(of range: WeightRange, start: LocalDate?, today: LocalDate) -> LocalDate {
        switch range.usable(hasStart: start != nil) {
        case .week: today.adding(days: -6)
        case .twoWeeks: today.adding(days: -13)
        case .month: today.adding(months: -1)
        case .threeMonths: today.adding(months: -3)
        case .sinceStart: [start, startPoint?.date].compactMap { $0 }.min() ?? today
        case .all: points.first?.date ?? today
        }
    }

    /// The day's point is its latest reading by time taken, then the one added
    /// later, then the higher ID.
    private static func isEarlier(_ a: WeightReading, _ b: WeightReading) -> Bool {
        (a.takenAt, a.createdAt, a.id ?? 0) < (b.takenAt, b.createdAt, b.id ?? 0)
    }

    /// The point closest to `date` in days, the earlier one on a tie. `points`
    /// are oldest first, so only the two around `date` can be closest.
    private static func closest(to date: LocalDate, in points: [WeightPoint]) -> WeightPoint? {
        let before = points.last { $0.date <= date }
        let after = points.first { $0.date > date }
        guard let before, let after else { return before ?? after }
        return before.date.days(to: date) <= date.days(to: after.date) ? before : after
    }
}

/// The numbers on the Weight tab: the latest values, the charts, the change
/// since the starting date, and which reading each day's point comes from.
struct WeightSummary: Hashable, Sendable {
    var weight: WeightSeries
    var bodyFat: WeightSeries

    /// The smallest span a chart's scale covers, in kg or percentage points,
    /// so that a change of 0.2 kg isn't drawn as a steep drop.
    private static let smallestSpan = 2.0
    /// The space above and below the line, as a part of the span.
    private static let margin = 0.1

    /// Weight and body fat are worked out separately, each with its own start
    /// point.
    static func compute(readings: [WeightReading], start: LocalDate?) -> WeightSummary {
        WeightSummary(
            weight: WeightSeries(readings: readings.filter { $0.kind == .weight }, start: start),
            bodyFat: WeightSeries(readings: readings.filter { $0.kind == .bodyFat }, start: start))
    }

    /// A chart's scale for its visible points' `shown` values. Nil with none.
    /// Never goes below 0.
    static func scale(for values: [Double]) -> ClosedRange<Double>? {
        guard let low = values.min(), let high = values.max() else { return nil }
        let span = max(high - low, smallestSpan)
        let middle = (low + high) / 2
        let reach = span / 2 + span * margin
        return max(middle - reach, 0)...(middle + reach)
    }
}
