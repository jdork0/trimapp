import Combine
import Foundation
import GRDB
import GRDBQuery

/// What the Weight tab shows.
struct WeightData: Hashable, Sendable {
    /// The list's lines, by day, then time, newest first. While body fat is
    /// hidden, lines with only body fat are left out. A line with a weight
    /// keeps its body fat, so that deleting it removes both.
    var weighIns: [WeighIn]
    /// From every reading. The tab shows its body fat only while that is on.
    var summary: WeightSummary
    var settings: AppSettings
    /// Deleted readings has at least one line to restore, and Weight's Apple
    /// Health switch is on.
    var hasDeleted: Bool

    static let empty = WeightData(
        weighIns: [], summary: .compute(readings: [], start: nil), settings: .defaults, hasDeleted: false)
}

/// Observes the readings and the settings for the Weight tab.
struct WeightRequest: ValueObservationQueryable {
    static var defaultValue: WeightData { .empty }

    func fetch(_ db: Database) throws -> WeightData {
        let settings = try AppSettings.fetch(db)
        let readings = try WeightReading.fetchAll(db)
        return WeightData(
            weighIns: WeighIn.group(readings)
                .filter { $0.weight != nil || settings.bodyFatEnabled }
                .sorted { $0.date != $1.date ? $0.date > $1.date : $0.takenAt > $1.takenAt },
            summary: .compute(readings: readings, start: settings.weightStart),
            settings: settings,
            hasDeleted: try settings.weightHealth && !DeletedReadingsRequest().fetch(db).isEmpty)
    }
}

/// Observes the weigh-ins deleted in Trim that can be restored, newest first:
/// not those that Apple Health reported deleted too, nor, while body fat is
/// hidden, those with only body fat.
struct DeletedReadingsRequest: ValueObservationQueryable {
    static var defaultValue: [DeletedWeighIn] { [] }

    func fetch(_ db: Database) throws -> [DeletedWeighIn] {
        let settings = try AppSettings.fetch(db)
        let readings = try DeletedReading.filter(Column("gone_from_health") == false).fetchAll(db)
        return DeletedWeighIn.group(readings).filter { $0.weight != nil || settings.bodyFatEnabled }
    }
}

/// Observes the weight used to estimate a day's exercise: the daily point
/// closest to that day, so that a past day uses the weight of the time. Nil
/// without a reading, or while weight isn't tracked.
struct ExerciseWeightRequest: ValueObservationQueryable {
    var date: LocalDate

    static var defaultValue: WeightPoint? { nil }

    func fetch(_ db: Database) throws -> WeightPoint? {
        guard try AppSettings.fetch(db).weightEnabled else { return nil }
        let readings = try WeightReading.filter(Column("kind") == WeightKind.weight.rawValue).fetchAll(db)
        return WeightSeries(readings: readings, start: date).startPoint
    }
}
