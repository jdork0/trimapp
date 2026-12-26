import Foundation
import GRDB

/// One day's steps from Apple Health (`day_steps` table). A sync replaces it.
struct DaySteps: Codable, Hashable, Sendable {
    var date: LocalDate
    /// Every step of the day.
    var steps: Int
    /// The steps outside the workouts Trim has, whose calories already include
    /// the steps taken during them. Never more than `steps`.
    var everydaySteps: Int
    /// From the weight and height at the last sync (`StepMath.kcalPerStep`).
    var kcalPerStep: Double

    var workoutSteps: Int { steps - everydaySteps }
}

extension DaySteps: FetchableRecord, PersistableRecord {
    static let databaseTableName = "day_steps"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase
}
