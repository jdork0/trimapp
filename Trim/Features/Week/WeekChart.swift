import Charts
import SwiftUI

/// Total or net calories for each of the 7 days, with each day's goal as a dashed
/// line and the average over the counted days as a solid line. A week with
/// one goal throughout shows it across the chart; a week where it changed
/// shows it stepping between the days. The lines are named in a key above
/// the chart, because they are often close together. Tapping a bar shows
/// that day's total below the chart, and its net when exercise adds to the
/// budget. The scale starts at 0, so net below 0 has no bar or average line,
/// only its number.
struct WeekChart: View {
    let summary: WeekSummary
    let calories: WeekCalories
    let exerciseMode: ExerciseMode
    @Environment(\.lineArt) private var lineArt
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if average != nil || !goalRows.isEmpty {
                key
            }

            Chart {
                ForEach(summary.rows, id: \.date) { row in
                    BarMark(
                        x: .value("Day", Self.label(row.date)),
                        y: .value("Calories", barKcal(row)),
                        width: .fixed(24))
                        .cornerRadius(lineArt ? 12 : 4)
                        // Future days are pre-logged: grey, though counted when they have food.
                        // In the line-art theme `WeekLine` draws the bars.
                        .foregroundStyle(barColor(row))
                        .opacity(lineArt || selected == nil || selected == Self.label(row.date) ? 1 : 0.45)
                        .accessibilityLabel(Format.shortDay(row.date))
                        .accessibilityValue(Format.dayKcal(row, mode: exerciseMode).joined(separator: ", "))
                }

                if let average, average >= 0 {
                    RuleMark(y: .value("Average", average))
                        .foregroundStyle(Color.primary)
                        .lineStyle(averageStyle)
                        .accessibilityLabel("Average")
                        .accessibilityValue("\(Format.kcal(average)) kcal")
                }

                if let goal = summary.uniformGoal {
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(goalStyle)
                        .accessibilityLabel("Goal")
                        .accessibilityValue("\(Format.kcal(goal)) kcal")
                } else if goalRows.count == 1, let row = goalRows.first, let goal = row.goal {
                    // A line through one point draws nothing.
                    PointMark(x: .value("Day", Self.label(row.date)), y: .value("Goal", goal))
                        .foregroundStyle(Color.secondary)
                        .accessibilityLabel("Goal, \(Format.shortDay(row.date))")
                        .accessibilityValue("\(Format.kcal(goal)) kcal")
                } else {
                    // Steps halfway between days. Days with no goal are
                    // left out, so the line joins the days either side.
                    ForEach(goalRows, id: \.date) { row in
                        if let goal = row.goal {
                            LineMark(
                                x: .value("Day", Self.label(row.date)),
                                y: .value("Goal", goal),
                                series: .value("Line", "Goal"))
                                .interpolationMethod(.stepCenter)
                                .foregroundStyle(Color.secondary)
                                .lineStyle(goalStyle)
                                .accessibilityLabel("Goal, \(Format.shortDay(row.date))")
                                .accessibilityValue("\(Format.kcal(goal)) kcal")
                        }
                    }
                }
            }
            .daySelection($selected)
            .chartBackground { proxy in
                if lineArt {
                    GeometryReader { geometry in
                        weekLine(proxy: proxy, geometry: geometry)
                    }
                }
            }
            .chartYScale(domain: 0...yTop)
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    AxisValueLabel()
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                }
            }
            .frame(height: 190)

            // A blank line until a bar is tapped, so the chart doesn't move.
            Text(selectionText ?? " ")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityHidden(selectionText == nil)
        }
        .padding(.vertical, 4)
    }

    /// The average line's value, over the counted days.
    private var average: Double? { summary.average(calories) }

    /// The bar's height: 0 for a day with net below 0.
    private func barKcal(_ row: WeekDay) -> Double { max(row.kcal(calories), 0) }

    private func barColor(_ row: WeekDay) -> Color {
        if lineArt { return selected == Self.label(row.date) ? LineArt.ink.opacity(0.12) : .clear }
        return row.isFuture ? .gray : .accentColor
    }

    @ViewBuilder
    private func weekLine(proxy: ChartProxy, geometry: GeometryProxy) -> some View {
        if let anchor = proxy.plotFrame {
            let plot = geometry[anchor]
            WeekLine(
                bars: summary.rows.compactMap { row in
                    guard let x = proxy.position(forX: Self.label(row.date)),
                          let y = proxy.position(forY: barKcal(row)) else { return nil }
                    return .init(x: plot.minX + x, top: plot.minY + y, isFuture: row.isFuture)
                },
                plot: plot)
        }
    }

    /// Thinner in the line-art theme, where the bars are lines too.
    private var averageStyle: StrokeStyle { StrokeStyle(lineWidth: lineArt ? 0.8 : 2, lineCap: .round) }
    private var goalStyle: StrokeStyle { StrokeStyle(lineWidth: lineArt ? 1.2 : 2, lineCap: .round, dash: [5, 4]) }

    /// Names each line next to a sample of its style.
    private var key: some View {
        HStack(spacing: 16) {
            if let average {
                ChartKeyItem(style: averageStyle, color: .primary, text: "Average \(Format.remainingKcal(average))")
            }
            if let goalKeyText {
                ChartKeyItem(style: goalStyle, color: .secondary, text: goalKeyText)
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .accessibilityHidden(true)
    }

    /// The days that have a goal, oldest first.
    private var goalRows: [WeekDay] {
        summary.rows.filter { $0.goal != nil }
    }

    /// "Goal 1,900", or "Goal 1,900–2,200" when the week's goals differ.
    /// Nil when no day has a goal.
    private var goalKeyText: String? {
        guard let range = summary.goalRange else { return nil }
        let low = Format.kcal(range.lowerBound)
        return range.lowerBound == range.upperBound ? "Goal \(low)" : "Goal \(low)–\(Format.kcal(range.upperBound))"
    }

    /// The top of the scale: the highest bar or line, plus some air.
    private var yTop: Double {
        let lines = [summary.goalRange?.upperBound, average].compactMap { $0 }
        let highest = (lines + summary.rows.map(barKcal)).max() ?? 0
        return max(highest * 1.1, 100)
    }

    /// Nil until a bar is tapped.
    private var selectionText: String? {
        guard let selected, let row = summary.rows.first(where: { Self.label($0.date) == selected }) else {
            return nil
        }
        return "\(Format.shortDay(row.date)): " + Format.dayKcal(row, mode: exerciseMode).joined(separator: " · ")
    }

    /// "Tue". Seven days in a row never share a weekday name.
    static func label(_ date: LocalDate) -> String {
        date.noonDate.formatted(.dateTime.weekday(.abbreviated))
    }
}

/// A line's name next to a sample of its style.
struct ChartKeyItem: View {
    let style: StrokeStyle
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Path { path in
                path.move(to: CGPoint(x: 1, y: 1))
                path.addLine(to: CGPoint(x: 21, y: 1))
            }
            .stroke(color, style: style)
            .frame(width: 22, height: 2)
            Text(text).foregroundStyle(.primary)
        }
    }
}

extension View {
    /// Selects the day tapped or dragged over in a week's chart, by its
    /// `WeekChart.label`. Tapping it again clears the selection.
    ///
    /// Selection set by a drag is cleared when the finger lifts, and a quick
    /// tap doesn't start one in a List, so this keeps the last day dragged
    /// over, and selects taps with a gesture of its own.
    func daySelection(_ selected: Binding<String?>) -> some View {
        chartXSelection(value: Binding(
            get: { selected.wrappedValue },
            set: { if let day = $0 { selected.wrappedValue = day } }))
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plotFrame = proxy.plotFrame else { return }
                            let x = location.x - geometry[plotFrame].origin.x
                            guard let day: String = proxy.value(atX: x) else { return }
                            selected.wrappedValue = selected.wrappedValue == day ? nil : day
                        }
                }
            }
    }
}
