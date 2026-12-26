import Foundation

/// What the resting-energy equation and the lowest suggestion depend on. The
/// raw values of these three types are stored and exported, so they must not
/// change.
enum Sex: String, CaseIterable, Sendable {
    case male, female
}

/// How much a day's activity multiplies resting energy. The factors are the
/// ones calculators commonly use, not from a study.
enum ActivityLevel: String, CaseIterable, Sendable {
    case sedentary, light, moderate
    case veryActive = "very_active"
    case extraActive = "extra_active"

    var factor: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .veryActive: 1.725
        case .extraActive: 1.9
        }
    }
}

/// How fast to lose or gain, in kg a week, or to stay the same weight.
enum WeightPace: String, CaseIterable, Sendable {
    /// Whatever the goal weight is, and without one.
    case maintain = "0"
    case quarter = "0.25"
    case half = "0.5"
    case threeQuarters = "0.75"

    var kgPerWeek: Double {
        switch self {
        case .maintain: 0
        case .quarter: 0.25
        case .half: 0.5
        case .threeQuarters: 0.75
        }
    }

    /// 7,700 kcal per kg, a rule of thumb that overestimates long-term loss.
    var kcalPerDay: Double { kgPerWeek * 7700 / 7 }
}

/// Which way the goal weight is from the latest weight.
enum WeightDirection: Sendable {
    case lose, maintain, gain

    /// Within this many kg of the goal counts as there, so that daily swings
    /// don't turn a deficit into a surplus.
    private static let margin = 1.0

    /// Compares the values as shown, to one decimal.
    init(from weight: Double, to goal: Double) {
        let change = WeightKind.rounded(WeightKind.rounded(goal) - WeightKind.rounded(weight))
        self = abs(change) <= Self.margin ? .maintain : change < 0 ? .lose : .gain
    }

    /// The fastest gain offered is 0.5 kg a week.
    var paces: [WeightPace] {
        self == .gain ? [.maintain, .quarter, .half] : WeightPace.allCases
    }

    /// `pace`, or the fastest one offered when it isn't.
    func usable(_ pace: WeightPace) -> WeightPace {
        paces.contains(pace) ? pace : .half
    }
}

/// An estimate of the calories a day that move the latest weight towards the
/// goal weight, or keep it the same, and how it was worked out. It never changes the daily goal.
struct CalorieSuggestion: Hashable, Sendable {
    /// How resting energy was worked out.
    enum Method: Hashable, Sendable {
        /// Mifflin-St Jeor (1990): weight, height, age and sex.
        case mifflinStJeor
        /// Cunningham (1991), also called Katch-McArdle: lean mass, from this
        /// body fat %.
        case cunningham(bodyFat: Double)
    }

    /// Why there is no suggestion.
    enum Unavailable: Error, Hashable, Sendable {
        case noGoalWeight, noReading, missingDetails, tooYoung
        /// Losing towards a weight that is underweight for the height.
        case goalUnderweight
        /// Maintenance is already at or below the lowest suggestion.
        case maintenanceTooLow(minimum: Double)
    }

    var method: Method
    /// Body fat was asked for, but no reading is close enough to the weight's.
    var bodyFatMissing: Bool
    var restingKcal: Double
    var maintenanceKcal: Double
    var direction: WeightDirection
    /// Nil when maintaining.
    var pace: WeightPace?
    /// The pace would have gone below the lowest suggestion, which is used
    /// instead.
    var isMinimum: Bool
    /// Rounded to 10 kcal.
    var kcal: Double

    /// Where the two formulas and the lowest suggestions come from, for About.
    /// The activity factors and 7,700 kcal per kg are rules of thumb.
    static let sources = [
        ("Mifflin-St Jeor formula (1990)", "2305711"),
        ("Cunningham formula (1991)", "1957828"),
        ("Lowest suggested calories: AHA/ACC/TOS guideline (2013)", "24222017"),
    ].map { title, id in
        (title: title, url: URL(string: "https://pubmed.ncbi.nlm.nih.gov/\(id)/")!)
    }

    static let youngestAge = 19
    private static let lowestBMI = 18.5
    private static let bodyFatDays = 30

    /// The lowest suggestion when losing: the low ends of the diets in the 2013
    /// AHA/ACC/TOS obesity guideline.
    static func minimum(for sex: Sex) -> Double {
        switch sex {
        case .male: 1500
        case .female: 1200
        }
    }

    /// `weight` and `bodyFat` are the latest points, and `year` is this year.
    /// The age can be a year high, before the birthday.
    static func compute(
        settings: AppSettings, weight: WeightPoint?, bodyFat: WeightPoint?, year: Int
    ) -> Result<CalorieSuggestion, Unavailable> {
        // Maintaining needs no goal weight, and ignores one.
        let goal = settings.weightPace == .maintain ? nil : settings.goalWeight
        guard goal != nil || settings.weightPace == .maintain else { return .failure(.noGoalWeight) }
        guard let weight else { return .failure(.noReading) }
        guard let sex = settings.sex, let birthYear = settings.birthYear, let height = settings.heightCm,
              let activity = settings.activityLevel
        else { return .failure(.missingDetails) }
        let age = year - birthYear
        guard age >= youngestAge else { return .failure(.tooYoung) }

        let direction = goal.map { WeightDirection(from: weight.value, to: $0) } ?? .maintain
        if direction == .lose, let goal, goal / pow(height / 100, 2) < lowestBMI { return .failure(.goalUnderweight) }

        let wantsBodyFat = settings.usesCunningham
        let usableBodyFat = wantsBodyFat
            ? bodyFat.flatMap { abs($0.date.days(to: weight.date)) <= bodyFatDays ? $0.value : nil } : nil
        let method: Method = usableBodyFat.map { .cunningham(bodyFat: $0) } ?? .mifflinStJeor
        let resting = switch method {
        case .mifflinStJeor:
            10 * weight.value + 6.25 * height - 5 * Double(age) + (sex == .male ? 5 : -161)
        case .cunningham(let percent):
            370 + 21.6 * weight.value * (1 - percent / 100)
        }
        let maintenance = resting * activity.factor

        let pace = direction == .maintain ? nil : direction.usable(settings.weightPace)
        var target = maintenance
        var isMinimum = false
        if let pace {
            target += direction == .lose ? -pace.kcalPerDay : pace.kcalPerDay
        }
        if direction == .lose {
            let minimum = minimum(for: sex)
            guard maintenance > minimum else { return .failure(.maintenanceTooLow(minimum: minimum)) }
            isMinimum = target < minimum
            target = max(target, minimum)
        }
        return .success(CalorieSuggestion(
            method: method, bodyFatMissing: wantsBodyFat && usableBodyFat == nil, restingKcal: resting,
            maintenanceKcal: maintenance, direction: direction, pace: pace, isMinimum: isMinimum,
            kcal: (target / 10).rounded(.toNearestOrAwayFromZero) * 10))
    }
}
