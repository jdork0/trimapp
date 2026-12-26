import Charts
import SwiftUI

/// Each day's steps from Apple Health, workouts included, with the step goal as
/// a dashed line. Looks and works like `WeekChart`. A day without steps has no
/// bar.
struct StepsChart: View {
    let days: [WeekDay]
    let steps: [LocalDate: Int]
    let goal: Int?
    @Environment(\.lineArt) private var lineArt
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Daily steps").font(.subheadline)
                Spacer()
                if let goal {
                    ChartKeyItem(style: goalStyle, color: .secondary, text: "Goal \(Format.steps(goal))")
                        .font(.footnote)
                        .monospacedDigit()
                        .accessibilityHidden(true)
                }
            }

            Chart {
                ForEach(days, id: \.date) { day in
                    BarMark(
                        x: .value("Day", WeekChart.label(day.date)),
                        y: .value("Steps", steps[day.date] ?? 0),
                        width: .fixed(24))
                        .cornerRadius(lineArt ? 12 : 4)
                        // In the line-art theme `WeekLine` draws the bars.
                        .foregroundStyle(barColor(day))
                        .opacity(lineArt || selected == nil || selected == WeekChart.label(day.date) ? 1 : 0.45)
                        .accessibilityLabel(Format.shortDay(day.date))
                        .accessibilityValue(Format.daySteps(steps[day.date]))
                }
                if let goal {
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(goalStyle)
                        .accessibilityLabel("Step goal")
                        .accessibilityValue(Format.daySteps(goal))
                }
            }
            .daySelection($selected)
            .chartBackground { proxy in
                if lineArt {
                    GeometryReader { geometry in
                        stepsLine(proxy: proxy, geometry: geometry)
                    }
                }
            }
            .chartYScale(domain: 0...yTop)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    AxisValueLabel()
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                }
            }
            .frame(height: 150)

            // A blank line until a bar is tapped, so the chart doesn't move.
            Text(selectionText ?? " ")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityHidden(selectionText == nil)
        }
        .padding(.vertical, 4)
    }

    private func barColor(_ day: WeekDay) -> Color {
        if lineArt { return selected == WeekChart.label(day.date) ? LineArt.ink.opacity(0.12) : .clear }
        return .accentColor
    }

    private var goalStyle: StrokeStyle { StrokeStyle(lineWidth: lineArt ? 1.2 : 2, lineCap: .round, dash: [5, 4]) }

    /// The top of the scale: the highest bar or the goal, plus some air.
    private var yTop: Double {
        max(Double(max(steps.values.max() ?? 0, goal ?? 0)) * 1.1, 1000)
    }

    @ViewBuilder
    private func stepsLine(proxy: ChartProxy, geometry: GeometryProxy) -> some View {
        if let anchor = proxy.plotFrame {
            let plot = geometry[anchor]
            WeekLine(
                bars: days.compactMap { day in
                    guard let x = proxy.position(forX: WeekChart.label(day.date)),
                          let y = proxy.position(forY: Double(steps[day.date] ?? 0)) else { return nil }
                    return .init(x: plot.minX + x, top: plot.minY + y, isFuture: day.isFuture)
                },
                plot: plot)
        }
    }

    /// Nil until a bar is tapped.
    private var selectionText: String? {
        guard let day = days.first(where: { WeekChart.label($0.date) == selected }) else { return nil }
        return "\(Format.shortDay(day.date)): \(Format.daySteps(steps[day.date]))"
    }
}
