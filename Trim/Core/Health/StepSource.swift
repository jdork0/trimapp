import Foundation

/// Where step counts come from: Apple Health, or a stand-in for tests and
/// previews.
protocol StepSource: Sendable {
    var isAvailable: Bool { get }
    /// True when this phone has never asked for access. Whether access was
    /// then allowed can't be known: Health answers as if it had no steps.
    func needsAccessRequest() async throws -> Bool
    func requestAccess() async throws
    /// Each day's steps from `start`, the start of a day, to `end`, without the
    /// steps recorded during `excluded`. Days with none are missing.
    func steps(from start: Date, to end: Date, excluding excluded: [DateInterval]) async throws -> [LocalDate: Int]
}
