import Foundation

/// Number parsing and the longer texts shared by the screens.
extension Format {
    /// A number typed by the user, in the locale's format or with a dot.
    /// Nil for empty or unreadable text.
    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        if let number = formatter.number(from: trimmed) {
            return number.doubleValue
        }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    /// A unit's name for the picker: "g", "1 medium (182 g)", "1 bar".
    static func unitName(_ unit: AmountUnit, basis: Basis, servingLabel: String?) -> String {
        switch unit {
        case .base:
            basis.baseUnitLabel ?? "serving"
        case .portion(let label, let amount):
            "\(label) (\(decimal(amount)) \(basis.baseUnitLabel ?? ""))"
        case .serving:
            servingLabel ?? "serving"
        }
    }

    /// An entry's amount: "250 g", "1.5 × 1 medium", "2 × 1 bar".
    static func amount(of entry: LogEntry) -> String {
        switch entry.amountUnit {
        case .base:
            "\(decimal(entry.quantity)) \(entry.basis.baseUnitLabel ?? "")"
        case .portion(let label, _):
            "\(decimal(entry.quantity)) × \(label)"
        case .serving:
            "\(decimal(entry.quantity)) × \(entry.servingLabel ?? "serving")"
        }
    }

    /// What a saved food's values are per: "100 g", "100 mL" or "1 bar".
    static func basisText(basis: Basis, servingLabel: String?) -> String {
        if let unit = basis.baseUnitLabel {
            return "100 \(unit)"
        }
        return servingLabel ?? "serving"
    }
}

extension Format {
    /// "Tue, Dec 8" in the user's locale.
    static func shortDay(_ date: LocalDate) -> String {
        date.noonDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "Dec 8".
    static func monthDay(_ date: LocalDate) -> String {
        date.noonDate.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Protein 20 g · Fat 9 g · Carbs 31 g": whole grams. Unknown values
    /// were already added as 0.
    static func macroLine(protein: Double, fat: Double, carbs: Double, locale: Locale = .current) -> String {
        [("Protein", protein), ("Fat", fat), ("Carbs", carbs)]
            .map { "\($0.0) \(whole($0.1, locale: locale)) g" }
            .joined(separator: " · ")
    }

    /// A nutrient total without its unit, for the Nutrients screen. "g" and
    /// "µg" values have one decimal below 10 ("0.4", "3") and none from 10
    /// up ("12"); "mg" values have none ("430").
    static func nutrient(_ value: Double, unit: String, locale: Locale = .current) -> String {
        unit != "mg" && value < 10 ? decimal(value, locale: locale) : whole(value, locale: locale)
    }

    /// A nutrient total against its target: "20 / 25 g", or "1,800 / 2,300 mg
    /// limit".
    static func nutrient(_ total: Double, of target: NutrientTarget, unit: String, locale: Locale = .current) -> String {
        let amounts = "\(nutrient(total, unit: unit, locale: locale)) / \(nutrient(target.amount, unit: unit, locale: locale)) \(unit)"
        return target.isLimit ? "\(amounts) limit" : amounts
    }

    /// The same for VoiceOver: "20 of 25 g", or "1,800 mg, limit 2,300 mg".
    static func spokenNutrient(
        _ total: Double, of target: NutrientTarget, unit: String, locale: Locale = .current
    ) -> String {
        let shown = nutrient(total, unit: unit, locale: locale)
        let amount = "\(nutrient(target.amount, unit: unit, locale: locale)) \(unit)"
        return target.isLimit ? "\(shown) \(unit), limit \(amount)" : "\(shown) of \(amount)"
    }

    /// A day's calories on the Week chart, in parts: "2,100 kcal", then
    /// "Net 1,800 kcal" when exercise adds to the budget.
    static func dayKcal(_ day: WeekDay, mode: ExerciseMode, locale: Locale = .current) -> [String] {
        var parts = ["\(kcal(day.totals.foodKcal, locale: locale)) kcal"]
        if mode == .addsToBudget {
            // Adding 0 turns -0 into 0, which would otherwise show as "-0".
            let net = day.totals.netKcal.rounded(.toNearestOrAwayFromZero) + 0
            parts.append("Net \(kcal(net, locale: locale)) kcal")
        }
        return parts
    }

    /// The day's remaining calories, with a minus sign when over the goal:
    /// 250.4 gives "250", -120 gives "-120". A value that rounds to 0 shows
    /// "0", never "-0".
    static func remainingKcal(_ value: Double, locale: Locale = .current) -> String {
        // Adding 0 turns -0 into 0.
        kcal(value.rounded(.toNearestOrAwayFromZero) + 0, locale: locale)
    }

    /// Exactly one decimal place: 2 gives "2.0", 1.44 gives "1.4".
    static func oneDecimal(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(
            .number.precision(.fractionLength(1)).rounded(rule: .toNearestOrAwayFromZero).locale(locale))
    }

    /// Standard drinks to one decimal: "1.4 standard drinks". Singular when
    /// the shown number is 1.0, so 0.9994 (a 142 mL glass at 12%) reads
    /// "1.0 standard drink".
    static func standardDrinks(_ value: Double, locale: Locale = .current) -> String {
        let text = oneDecimal(value, locale: locale)
        return text == oneDecimal(1, locale: locale) ? "\(text) standard drink" : "\(text) standard drinks"
    }

    /// The warning before deleting a removed meal slot:
    /// "Delete “Brunch” and its 12 items on 5 days? This can't be undone."
    /// Items are the slot's entries and drinks together. Singular for 1:
    /// "1 item on 1 day". Everyday foods are mentioned when it has some:
    /// "… and its everyday foods?", alone for a slot with no items.
    static func deleteSlotWarning(name: String, usage: AppDatabase.SlotUsage) -> String {
        let items = usage.entries == 1 ? "1 item" : "\(usage.entries) items"
        let days = usage.days == 1 ? "1 day" : "\(usage.days) days"
        let parts = [
            "“\(name)”",
            usage.entries > 0 || !usage.hasEverydayMeal ? "its \(items) on \(days)" : nil,
            usage.hasEverydayMeal ? "its everyday foods" : nil,
        ].compactMap { $0 }
        return "Delete \(parts.formatted(.list(type: .and).locale(Locale(identifier: "en_CA"))))? This can't be undone."
    }

    /// The note on a week's Nutrients screen: "Average per day over the 3
    /// days with food or drinks logged." Singular for 1: "the 1 day".
    static func weekAverageNote(days: Int) -> String {
        let counted = days == 1 ? "1 day" : "\(days) days"
        return "Average per day over the \(counted) with food or drinks logged."
    }

    /// The Alcohol header's second line: the day's standard drinks, every
    /// drink included, then " · Carbs n g" for the drinks the section lists
    /// when it lists any. `nil` hides the line: no standard drinks and
    /// nothing listed. A listed 0% drink keeps the line, for its carbs.
    static func alcoholHeaderLine(
        dayStandardDrinks: Double, listedCarbs: Double, listsDrinks: Bool, locale: Locale = .current
    ) -> String? {
        guard dayStandardDrinks > 0 || listsDrinks else { return nil }
        let standard = standardDrinks(dayStandardDrinks, locale: locale)
        return listsDrinks ? "\(standard) · Carbs \(whole(listedCarbs, locale: locale)) g" : standard
    }

    /// "8,412".
    static func steps(_ value: Int, locale: Locale = .current) -> String {
        value.formatted(.number.locale(locale))
    }

    /// A day on the Steps chart: "8,412 steps", or "No steps" without any.
    static func daySteps(_ value: Int?, locale: Locale = .current) -> String {
        guard let value, value > 0 else { return "No steps" }
        return "\(steps(value, locale: locale)) \(value == 1 ? "step" : "steps")"
    }

    /// The Steps row's title: "Steps (8,412)", or "Steps (8,412 of 10,000)"
    /// with a goal.
    static func stepsTitle(_ value: Int, goal: Int?, locale: Locale = .current) -> String {
        let count = steps(value, locale: locale)
        return goal.map { "Steps (\(count) of \(steps($0, locale: locale)))" } ?? "Steps (\(count))"
    }

    /// Under a day's steps, how their calories were worked out:
    /// "3,100 in workouts. 312 above 5,000 counted."
    /// `hasTyped` is true when the day has typed-in exercise, which is taken
    /// off the steps' calories.
    static func stepsNote(
        _ day: DaySteps, baseline: Int, kcal: Double, hasTyped: Bool, locale: Locale = .current
    ) -> String {
        let workout = day.workoutSteps > 0 ? "\(steps(day.workoutSteps, locale: locale)) in workouts. " : ""
        let above = day.everydaySteps - baseline
        guard above > 0 else {
            let rest = day.workoutSteps > 0 ? "The rest count" : "Counted"
            return "\(workout)\(rest) above \(steps(baseline, locale: locale))."
        }
        if hasTyped, kcal == 0 { return "\(workout)Covered by exercise you entered." }
        let counted = "\(steps(above, locale: locale)) above \(steps(baseline, locale: locale)) counted"
        return "\(workout)\(counted)\(hasTyped ? ", less exercise you entered" : "")."
    }

    /// Under the Exercise header when a limit counts less than was logged:
    /// "200 kcal logged · 100 kcal added to budget". Nil when all of it counts.
    static func exerciseHeaderLine(logged: Double, counted: Double, locale: Locale = .current) -> String? {
        guard counted < logged else { return nil }
        return "\(kcal(logged, locale: locale)) kcal logged · \(kcal(counted, locale: locale)) kcal added to budget"
    }
}

// The Weight tab. Every value is rounded with `WeightKind.rounded` first, so
// the same reading never shows two ways.
extension Format {
    /// "82.4 kg".
    static func weight(_ value: Double, locale: Locale = .current) -> String {
        "\(oneDecimal(WeightKind.rounded(value), locale: locale)) kg"
    }

    /// "21.3%".
    static func bodyFat(_ value: Double, locale: Locale = .current) -> String {
        "\(oneDecimal(WeightKind.rounded(value), locale: locale))%"
    }

    /// "82.4 kg" or "21.3%".
    static func reading(_ value: Double, kind: WeightKind, locale: Locale = .current) -> String {
        switch kind {
        case .weight: weight(value, locale: locale)
        case .bodyFat: bodyFat(value, locale: locale)
        }
    }

    /// How far the latest weight is from the goal: "7.4 kg to lose", "3.0 kg to
    /// gain", or "At your goal" when close enough (`WeightDirection`).
    static func toGoal(from weight: Double, goal: Double, locale: Locale = .current) -> String {
        let left = self.weight(abs(WeightKind.rounded(goal) - WeightKind.rounded(weight)), locale: locale)
        return switch WeightDirection(from: weight, to: goal) {
        case .lose: "\(left) to lose"
        case .maintain: "At your goal"
        case .gain: "\(left) to gain"
        }
    }

    /// "82.4 kg, 21.3%", or only the value a weigh-in has or shows.
    static func weighIn(_ weighIn: WeighIn, showsBodyFat: Bool, locale: Locale = .current) -> String {
        [weighIn.weight, showsBodyFat ? weighIn.bodyFat : nil]
            .compactMap { $0.map { reading($0.value, kind: $0.kind, locale: locale) } }
            .joined(separator: ", ")
    }

    /// A change without its unit: "-2.4", "+1.5" or "0.0".
    static func signedChange(_ change: Double, locale: Locale = .current) -> String {
        let rounded = WeightKind.rounded(change)
        // -0.04 rounds to -0, which would show as "-0.0".
        guard rounded != 0 else { return oneDecimal(0, locale: locale) }
        return (rounded > 0 ? "+" : "") + oneDecimal(rounded, locale: locale)
    }

    /// The change since a point: "-2.4 kg since Mar 9 (82.4 kg)",
    /// "+1.5 points since Mar 9 (21.3%)" or "No change since Mar 9 (82.4 kg)".
    static func weightChange(
        _ change: Double, kind: WeightKind, from first: WeightPoint, today: LocalDate, locale: Locale = .current
    ) -> String {
        let since = "since \(dayAndValue(first, kind: kind, today: today, locale: locale))"
        guard WeightKind.rounded(change) != 0 else { return "No change \(since)" }
        let number = signedChange(change, locale: locale)
        switch kind {
        case .weight: return "\(number) kg \(since)"
        case .bodyFat: return "\(number) points \(since)"
        }
    }

    /// "Mar 9 (82.4 kg)" or "Mar 9 (21.3%)".
    private static func dayAndValue(
        _ point: WeightPoint, kind: WeightKind, today: LocalDate, locale: Locale
    ) -> String {
        "\(monthDay(point.date, today: today, locale: locale)) (\(reading(point.value, kind: kind, locale: locale)))"
    }

    /// "Dec 8", or "Dec 8, 2025" when that isn't this year.
    static func monthDay(_ date: LocalDate, today: LocalDate, locale: Locale = .current) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day().locale(locale)
        return date.noonDate.formatted(date.year == today.year ? style : style.year())
    }

    /// The time of a reading taken at `takenAt`, in Unix seconds, in its stored
    /// UTC offset: "7:05 AM".
    static func time(_ takenAt: Double, utcOffset: Int, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = TimeZone(secondsFromGMT: utcOffset) ?? .gmt
        return Date(timeIntervalSince1970: takenAt).formatted(style)
    }
}

extension LocalDate {
    /// The day `date` falls on, in the current time zone.
    init(containing date: Date) {
        self = .today(now: date)
    }

    /// Noon on this day in the current time zone, for date pickers and
    /// formatting.
    var noonDate: Date {
        noon(in: .gregorian(timeZone: .current)) ?? .now
    }
}
