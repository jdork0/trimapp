import Foundation

/// What changed in Health for one kind of reading since an anchor.
struct ReadingChanges: Sendable {
    var added: [HealthReading]
    var deleted: [UUID]
    /// Where the next query continues from.
    var anchor: Data

    var isEmpty: Bool { added.isEmpty && deleted.isEmpty }
}

/// Where weight and body fat come from: Apple Health, or a stand-in for tests
/// and previews.
protocol WeightSource: Sendable {
    var isAvailable: Bool { get }
    /// True when this phone has never asked for access to both kinds. Whether
    /// access was then allowed can't be known: Health answers as if it had no
    /// readings.
    func needsAccessRequest() async throws -> Bool
    func requestAccess() async throws
    /// The readings added or deleted after `anchor`, from any date. A nil or
    /// unreadable anchor reads them all.
    func changes(of kind: WeightKind, anchor: Data?) async throws -> ReadingChanges
    func readings(of kind: WeightKind, ids: Set<UUID>) async throws -> [HealthReading]
}
