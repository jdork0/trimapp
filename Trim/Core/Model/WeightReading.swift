import Foundation
import GRDB

/// What a reading measures.
enum WeightKind: String, Codable, CaseIterable, Sendable {
    case weight
    case bodyFat = "body_fat"

    /// The values Trim accepts: kg, or percent from 0 to 100. Checked here and
    /// not in the database, so widening them needs no migration.
    var limits: ClosedRange<Double> {
        switch self {
        case .weight: 20...350
        case .bodyFat: 1...75
        }
    }

    /// False for a value outside the limits or one that isn't finite.
    func isValid(_ value: Double) -> Bool {
        value.isFinite && limits.contains(value)
    }

    /// One decimal, with halves away from zero. The only rounding used for
    /// showing a value outside the form, so no two screens show one reading
    /// differently.
    static func rounded(_ value: Double) -> Double {
        (value * 10).rounded(.toNearestOrAwayFromZero) / 10
    }
}

/// One measurement, typed in or copied from Apple Health (`weight_reading`
/// table). A weigh-in with body fat is two of these.
struct WeightReading: Codable, Hashable, Identifiable, Sendable {
    var id: Int64?
    var kind: WeightKind
    /// Kg, or percent from 0 to 100. Not rounded.
    var value: Double
    /// The day it belongs to, which never moves by itself.
    var date: LocalDate
    /// Unix seconds.
    var takenAt: Double
    /// Seconds east of UTC in the time zone `date` was worked out in, at
    /// `takenAt`. The time is shown in it, so it always falls on `date`.
    var utcOffset: Int
    /// When it was added to Trim. Unix seconds.
    var createdAt: Double

    // The rest is nil for a typed reading.

    /// The reading's ID in Apple Health.
    var healthUuid: String? = nil
    /// The bundle ID and name of the app that recorded it.
    var sourceId: String? = nil
    var sourceName: String? = nil

    /// Copied from Apple Health.
    var isSynced: Bool { healthUuid != nil }
}

extension WeightReading: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "weight_reading"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

/// One reading as Apple Health gives it.
struct HealthReading: Hashable, Sendable {
    var id: UUID
    var kind: WeightKind
    /// Kg, or percent from 0 to 100.
    var value: Double
    /// The bundle ID and name of the app that recorded it.
    var sourceID: String
    var sourceName: String
    var takenAt: Date
    /// Where it was recorded, when the app saved that.
    var timeZone: TimeZone?

    /// The day it was taken, where it was recorded, or in the phone's time
    /// zone when that isn't known.
    var date: LocalDate {
        .today(calendar: .gregorian(timeZone: timeZone ?? .current), now: takenAt)
    }

    /// Seconds east of UTC in the same time zone, when it was taken.
    var utcOffset: Int {
        (timeZone ?? .current).secondsFromGMT(for: takenAt)
    }
}

/// A Health reading that was deleted in Trim (`weight_deleted` table). It keeps
/// a sync from adding the reading again. Its value isn't kept.
struct DeletedReading: Codable, Hashable, Identifiable, Sendable {
    var healthUuid: String
    var kind: WeightKind
    var date: LocalDate
    var sourceId: String
    var sourceName: String
    /// Unix seconds.
    var takenAt: Double
    var utcOffset: Int
    /// Apple Health reported it deleted too, so it can't be restored. The row
    /// stays, to keep out a copy that its app saves again.
    var isGoneFromHealth = false

    var id: String { healthUuid }

    private enum CodingKeys: String, CodingKey {
        case healthUuid, kind, date, sourceId, sourceName, takenAt, utcOffset
        /// The `gone_from_health` column.
        case isGoneFromHealth = "goneFromHealth"
    }
}

extension DeletedReading: FetchableRecord, PersistableRecord {
    static let databaseTableName = "weight_deleted"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase
}

/// The readings taken together, shown as one line: a weight, a body fat % or
/// both, never neither.
struct WeighIn: Hashable, Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        var weight: Int64?
        var bodyFat: Int64?
    }

    /// How close two times must be to count as the same: less than this many
    /// seconds apart. Used for joining readings into one weigh-in, and for
    /// recognising a reading that Health sends again.
    static let sameTime: TimeInterval = 1

    var weight: WeightReading?
    var bodyFat: WeightReading?

    var id: ID { ID(weight: weight?.id, bodyFat: bodyFat?.id) }
    var takenAt: Double { main.takenAt }
    var date: LocalDate { main.date }
    var utcOffset: Int { main.utcOffset }
    /// Nil for a typed weigh-in.
    var sourceId: String? { main.sourceId }
    var sourceName: String? { main.sourceName }

    /// The reading the line's time, day and source come from. The two can
    /// differ slightly.
    private var main: WeightReading {
        guard let reading = weight ?? bodyFat else { preconditionFailure("A weigh-in has no reading") }
        return reading
    }

    /// Joins each weight with a body fat reading from the same source taken
    /// less than `sameTime` apart. Typed readings join only with each other.
    /// Newest first.
    static func group(_ readings: [WeightReading]) -> [WeighIn] {
        let sorted = readings.sorted {
            $0.takenAt != $1.takenAt ? $0.takenAt > $1.takenAt : ($0.id ?? 0) < ($1.id ?? 0)
        }
        return pairs(sorted)
            .map { WeighIn(weight: $0.weight, bodyFat: $0.bodyFat) }
            .sorted { $0.takenAt > $1.takenAt }
    }
}

/// A weigh-in that was deleted in Trim, as one line of Deleted readings.
struct DeletedWeighIn: Hashable, Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        var weight: String?
        var bodyFat: String?
    }

    var weight: DeletedReading?
    var bodyFat: DeletedReading?

    var id: ID { ID(weight: weight?.id, bodyFat: bodyFat?.id) }
    var takenAt: Double { main.takenAt }
    var date: LocalDate { main.date }
    var utcOffset: Int { main.utcOffset }
    var sourceId: String { main.sourceId }
    var sourceName: String { main.sourceName }

    /// As in `WeighIn`.
    private var main: DeletedReading {
        guard let reading = weight ?? bodyFat else { preconditionFailure("A deleted weigh-in has no reading") }
        return reading
    }

    /// The same rules as `WeighIn.group`.
    static func group(_ readings: [DeletedReading]) -> [DeletedWeighIn] {
        let sorted = readings.sorted {
            $0.takenAt != $1.takenAt ? $0.takenAt > $1.takenAt : $0.id < $1.id
        }
        return pairs(sorted)
            .map { DeletedWeighIn(weight: $0.weight, bodyFat: $0.bodyFat) }
            .sorted { $0.takenAt > $1.takenAt }
    }
}

/// What joining needs to know about a live or deleted reading.
private protocol JoinableReading {
    var kind: WeightKind { get }
    var takenAt: Double { get }
    /// Nil for a typed reading.
    var joinSource: String? { get }
}

extension WeightReading: JoinableReading {
    fileprivate var joinSource: String? { sourceId }
}

extension DeletedReading: JoinableReading {
    fileprivate var joinSource: String? { sourceId }
}

/// A line being put together. `newest` is the time of its first reading.
private struct ReadingPair<Reading: JoinableReading> {
    var newest: Double
    var source: String?
    var weight: Reading?
    var bodyFat: Reading?

    init(_ reading: Reading) {
        newest = reading.takenAt
        source = reading.joinSource
        add(reading)
    }

    func hasRoom(for reading: Reading) -> Bool {
        source == reading.joinSource && (reading.kind == .weight ? weight == nil : bodyFat == nil)
    }

    mutating func add(_ reading: Reading) {
        switch reading.kind {
        case .weight: weight = reading
        case .bodyFat: bodyFat = reading
        }
    }
}

/// Puts each reading, newest first, into the first pair that has room for it.
/// A second reading of one kind starts its own pair.
private func pairs<Reading: JoinableReading>(_ sorted: [Reading]) -> [ReadingPair<Reading>] {
    var pairs: [ReadingPair<Reading>] = []
    for reading in sorted {
        // Pairs are in order of `newest`, so the close ones are at the end.
        var match: Int?
        for index in pairs.indices.reversed() {
            guard pairs[index].newest - reading.takenAt < WeighIn.sameTime else { break }
            if pairs[index].hasRoom(for: reading) { match = index }
        }
        if let match {
            pairs[match].add(reading)
        } else {
            pairs.append(ReadingPair(reading))
        }
    }
    return pairs
}
