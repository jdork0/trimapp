import Foundation

extension String {
    /// The text without leading and trailing spaces.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Nil for an empty string.
    var nonEmpty: String? { isEmpty ? nil : self }
}
