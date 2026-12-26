import Combine
import Foundation
import GRDB
import GRDBQuery

/// The user's settings, read from the `setting` table, with the current
/// goal from `goal_change` and macro split from `macro_goal_change`. A missing row means
/// the default from "Fixed values": no goal, exercise tracked and adding to
/// the budget, alcohol tracking off, the week as the 7 days ending on the
/// day shown, nutrient tracking off with nothing hidden, and weight off, with
/// body fat hidden, no weight from Apple Health, no starting date and no goal
/// weight. Steps are off, and count above `StepMath.defaultBaseline`.
struct AppSettings: Hashable, Sendable {
    /// The current goal, the latest in `goal_change`: what Settings shows
    /// and edits. A given date's goal comes from `GoalHistory.goal(on:)`.
    var goalKcal: Double?
    /// The current macro split, nil while macro goals are off. A given date's
    /// comes from `MacroGoalHistory.goals(on:)`.
    var macroGoals: MacroGoals? = nil
    var exerciseMode: ExerciseMode
    /// The whole percentage of logged exercise that adds to the budget,
    /// 1 to 99, or nil to count all of it.
    var exercisePercent: Double?
    /// The most kcal exercise can add to the budget, applied after
    /// `exercisePercent`, or nil for no maximum.
    var exerciseMaxKcal: Double?
    /// Shows the Alcohol section on every day, not only days with drinks.
    var alcoholEnabled = false
    /// Which 7 days the Week screen shows.
    var weekStart = WeekStart.rolling
    /// Shows the nutrients beyond calories and macros: the Nutrients
    /// screens and the extra fields when editing a saved food. The form for
    /// a new food always shows them. Values are saved either way.
    var nutrientsEnabled = false
    /// Nutrients left off the Nutrients screens and a saved food's form. A
    /// new food still shows them, and their values are still saved.
    var hiddenNutrients: Set<NutrientField> = []
    /// Shows Health Canada's amounts for `sex` and `birthYear` on the Nutrients
    /// screens (`nutrientTargets(inYear:)`).
    var nutrientTargetsEnabled = false
    /// Workouts that start from here on are copied from Apple Health: the
    /// start of the day it was turned on. Nil when it is off.
    var healthSince: Date?
    /// The day steps from Apple Health were turned on. Nil when they are off,
    /// which also hides the ones already copied.
    var stepsSince: LocalDate? = nil
    /// The steps a day, outside workouts, that add no calories.
    var stepBaseline = StepMath.defaultBaseline
    /// Steps a day to aim for, workouts included. Only shown: it never changes
    /// the calories. Nil for none.
    var stepGoal: Int? = nil
    /// Shows the Weight tab. Off also pauses its Apple Health sync.
    var weightEnabled = false
    /// Shows body fat on the Weight tab. It is copied from Apple Health
    /// either way.
    var bodyFatEnabled = false
    /// Copies weight and body fat from Apple Health.
    var weightHealth = false
    /// The day the Weight tab measures the change from. Nil for none.
    var weightStart: LocalDate? = nil
    /// Kg. Nil for none.
    var goalWeight: Double? = nil
    var weightPace = WeightPace.half
    // The rest are for the suggested calories, and sex and birth year also for
    // nutrient targets. Nil until entered.
    var sex: Sex? = nil
    var birthYear: Int? = nil
    var heightCm: Double? = nil
    var activityLevel: ActivityLevel? = nil
    /// Works out the suggestion from body fat. Counts only while
    /// `bodyFatEnabled` is on.
    var suggestWithBodyFat = false

    /// Steps show, and add calories, only while exercise is tracked.
    var showsSteps: Bool { exerciseMode != .off && stepsSince != nil }

    /// Whether the suggestion uses the Cunningham formula rather than Mifflin-St
    /// Jeor. A choice kept while body fat is hidden doesn't count.
    var usesCunningham: Bool { bodyFatEnabled && suggestWithBodyFat }

    /// The `NutrientField`s to show, in label order: none with tracking off.
    var visibleNutrients: [NutrientField] {
        nutrientsEnabled ? NutrientField.allCases.filter { !hiddenNutrients.contains($0) } : []
    }

    /// The `nutrients_hidden` value: raw values in label order, comma-separated.
    static func hiddenNutrientsValue(_ fields: Set<NutrientField>) -> String {
        NutrientField.allCases.filter(fields.contains).map(\.rawValue).joined(separator: ",")
    }

    /// A whole number from 1 to 99. 0 would match "tracked only" and 100
    /// would match no percentage. Checked by `setExercisePercent` and the
    /// Settings field.
    static func isValidExercisePercent(_ percent: Double) -> Bool {
        (1...99).contains(percent) && percent.rounded() == percent
    }

    /// Above 0 and finite. Checked by `setExerciseMaxKcal` and the Settings
    /// field.
    static func isValidExerciseMax(_ kcal: Double) -> Bool {
        kcal > 0 && kcal.isFinite
    }

    /// Checked by `setStepBaseline`, the Settings field and when read.
    static func isValidStepBaseline(_ steps: Double) -> Bool {
        (0...100_000).contains(steps) && steps.rounded() == steps
    }

    /// Checked by `setStepGoal`, Settings and when read.
    static func isValidStepGoal(_ steps: Double) -> Bool {
        steps >= 1 && isValidStepBaseline(steps)
    }

    /// In cm. Checked by `setHeight` and when read.
    static func isValidHeight(_ cm: Double) -> Bool {
        (100...250).contains(cm)
    }

    /// The first birth year accepted. `setBirthYear` also refuses years after
    /// this one.
    static let firstBirthYear = 1900

    static let defaults = AppSettings(goalKcal: nil, exerciseMode: .addsToBudget)

    /// `goal_kcal` was a key until v11 moved the goal to `goal_change`.
    enum Key: String {
        case exerciseMode = "exercise_mode"
        case exercisePercent = "exercise_percent"
        case exerciseMaxKcal = "exercise_max_kcal"
        case alcoholEnabled = "alcohol_enabled"
        case weekStart = "week_start"
        case nutrientsEnabled = "nutrients_enabled"
        case nutrientsHidden = "nutrients_hidden"
        case nutrientTargets = "nutrient_targets"
        case healthSince = "health_since"
        /// Where the last sync got to in Apple Health (`HealthSync`).
        case healthAnchor = "health_anchor"
        case stepsSince = "steps_since"
        case stepBaseline = "steps_baseline"
        case stepGoal = "steps_goal"
        case weightEnabled = "weight_enabled"
        case bodyFatEnabled = "body_fat_enabled"
        case weightHealth = "weight_health"
        /// Where the last sync got to in Apple Health, one per `WeightKind`.
        case weightAnchor = "weight_anchor"
        case bodyFatAnchor = "body_fat_anchor"
        case weightStart = "weight_start"
        case goalWeight = "goal_weight"
        case weightPace = "weight_pace"
        case sex
        case birthYear = "birth_year"
        case heightCm = "height_cm"
        case activityLevel = "activity_level"
        case suggestWithBodyFat = "suggest_with_body_fat"
    }

    static func fetch(_ db: Database) throws -> AppSettings {
        let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM setting")
        var settings = AppSettings.defaults
        settings.goalKcal = try GoalHistory.fetch(db).current
        settings.macroGoals = try MacroGoalHistory.fetch(db).current
        for row in rows {
            let value: String = row["value"]
            switch Key(rawValue: row["key"]) {
            case .exerciseMode:
                settings.exerciseMode = ExerciseMode(rawValue: value) ?? defaults.exerciseMode
            // A value the setters wouldn't accept reads as no limit.
            case .exercisePercent:
                settings.exercisePercent = Double(value).flatMap { isValidExercisePercent($0) ? $0 : nil }
            case .exerciseMaxKcal:
                settings.exerciseMaxKcal = Double(value).flatMap { isValidExerciseMax($0) ? $0 : nil }
            case .alcoholEnabled:
                settings.alcoholEnabled = value == "1"
            case .weekStart:
                settings.weekStart = WeekStart(rawValue: value) ?? defaults.weekStart
            case .nutrientsEnabled:
                settings.nutrientsEnabled = value == "1"
            case .nutrientsHidden:
                // Unknown codes are ignored.
                settings.hiddenNutrients = Set(value.split(separator: ",").compactMap { NutrientField(rawValue: String($0)) })
            case .nutrientTargets:
                settings.nutrientTargetsEnabled = value == "1"
            case .healthSince:
                settings.healthSince = healthDate(value)
            case .stepsSince:
                settings.stepsSince = LocalDate(iso: value)
            case .stepBaseline:
                settings.stepBaseline = Double(value).flatMap { isValidStepBaseline($0) ? Int($0) : nil }
                    ?? defaults.stepBaseline
            case .stepGoal:
                settings.stepGoal = Double(value).flatMap { isValidStepGoal($0) ? Int($0) : nil }
            case .weightEnabled:
                settings.weightEnabled = value == "1"
            case .bodyFatEnabled:
                settings.bodyFatEnabled = value == "1"
            case .weightHealth:
                settings.weightHealth = value == "1"
            case .weightStart:
                settings.weightStart = LocalDate(iso: value)
            case .goalWeight:
                settings.goalWeight = Double(value).flatMap { WeightKind.weight.isValid($0) ? $0 : nil }
            case .weightPace:
                settings.weightPace = WeightPace(rawValue: value) ?? defaults.weightPace
            case .sex:
                settings.sex = Sex(rawValue: value)
            case .birthYear:
                settings.birthYear = Int(value).flatMap { $0 >= firstBirthYear ? $0 : nil }
            case .heightCm:
                settings.heightCm = Double(value).flatMap { isValidHeight($0) ? $0 : nil }
            case .activityLevel:
                settings.activityLevel = ActivityLevel(rawValue: value)
            case .suggestWithBodyFat:
                settings.suggestWithBodyFat = value == "1"
            case .healthAnchor, .weightAnchor, .bodyFatAnchor, nil:
                break
            }
        }
        return settings
    }

    /// The `health_since` value as a date. Nil when unreadable, which reads
    /// as off.
    static func healthDate(_ value: String) -> Date? {
        guard let seconds = Double(value), seconds.isFinite else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    static func write(_ db: Database, key: Key, value: String) throws {
        try db.execute(
            sql: "INSERT INTO setting (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            arguments: [key.rawValue, value])
    }

    static func delete(_ db: Database, key: Key) throws {
        try db.execute(sql: "DELETE FROM setting WHERE key = ?", arguments: [key.rawValue])
    }
}

extension WeightKind {
    /// The setting that holds this kind's bookmark in Apple Health.
    var anchorKey: AppSettings.Key {
        switch self {
        case .weight: .weightAnchor
        case .bodyFat: .bodyFatAnchor
        }
    }
}

/// Observes the settings for SwiftUI.
struct SettingsRequest: ValueObservationQueryable {
    static var defaultValue: AppSettings { .defaults }

    func fetch(_ db: Database) throws -> AppSettings {
        try AppSettings.fetch(db)
    }
}
