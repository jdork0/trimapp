import Foundation

/// Number display shared by the screens. Apart from `Format.swift`, because
/// the file preview (`TrimPreview`) has only this part.
enum Format {
    /// Calories as a whole number: 143.36 gives "143".
    static func kcal(_ value: Double, locale: Locale = .current) -> String {
        whole(value, locale: locale)
    }

    /// A whole number, rounded half away from zero: 12.5 gives "13".
    static func whole(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(
            .number.precision(.fractionLength(0)).rounded(rule: .toNearestOrAwayFromZero).locale(locale))
    }

    /// Macros and amounts to one decimal place, without a trailing ".0":
    /// 3.25 gives "3.3", 5.0 gives "5".
    static func decimal(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(
            .number.precision(.fractionLength(0...1)).rounded(rule: .toNearestOrAwayFromZero)
                .grouping(.never).locale(locale))
    }

    /// A stored value put back into a text field, with up to 3 decimals so
    /// saving it again doesn't round it: 4.25 gives "4.25", 5.0 gives "5".
    static func editable(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(
            .number.precision(.fractionLength(0...3)).rounded(rule: .toNearestOrAwayFromZero)
                .grouping(.never).locale(locale))
    }

    /// "P 3.2 · F 1 · C ?" with "?" for an unknown value.
    static func macros(_ values: Nutrients) -> String {
        func part(_ letter: String, _ value: Double?) -> String {
            "\(letter) \(value.map { decimal($0) } ?? "?")"
        }
        return [part("P", values.protein), part("F", values.fat), part("C", values.carbs)].joined(separator: " · ")
    }
}
