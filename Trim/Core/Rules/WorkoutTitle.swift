import Foundation

/// The description given to a run, walk, hike or ride from Apple Health:
/// "Indoor Run (5.01km / 35:00)". Typed-in runs read "Run (5km)".
enum WorkoutTitle {
    /// `indoor` is nil when the app that recorded the workout didn't say.
    /// A distance or time that is missing or rounds to 0 is left out.
    static func title(
        _ activity: String, indoor: Bool?, kilometers: Double?, seconds: Double, locale: Locale = .current
    ) -> String {
        let name = indoor.map { "\($0 ? "Indoor" : "Outdoor") \(activity)" } ?? activity
        let details = [distance(kilometers, locale: locale), time(seconds)].compactMap { $0 }
        return details.isEmpty ? name : "\(name) (\(details.joined(separator: " / ")))"
    }

    /// Up to 2 decimals: "5.01km", "5km".
    private static func distance(_ kilometers: Double?, locale: Locale) -> String? {
        guard let kilometers, kilometers.isFinite, kilometers >= 0.005 else { return nil }
        let number = kilometers.formatted(
            .number.precision(.fractionLength(0...2)).rounded(rule: .toNearestOrAwayFromZero)
                .grouping(.never).locale(locale))
        return "\(number)km"
    }

    /// "35:00", or "1:02:05" from an hour up.
    private static func time(_ seconds: Double) -> String? {
        guard seconds.isFinite, seconds >= 0.5, let total = Int(exactly: seconds.rounded()) else { return nil }
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }
}
