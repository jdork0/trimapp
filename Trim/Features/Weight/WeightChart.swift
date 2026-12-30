import Charts
import SwiftUI

/// Weight or body fat over a range, with one point per day, and the change over
/// that range. The scale fits the data instead of starting at 0, as the Week
/// chart's does, which would flatten a change of 1 or 2 kg. Tapping or dragging
/// picks the nearest day and shows its value below.
struct WeightChart: View {
    let window: WeightWindow
    let kind: WeightKind
    @Environment(\.lineArt) private var lineArt
    /// Kept here, so that dragging doesn't redraw the list. `body` never reads
    /// its day, so dragging doesn't rebuild the line either, which takes too
    /// long with years of readings.
    @State private var selection = WeightSelection()

    /// Above this many points, dots would run together.
    private static let mostDots = 62

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.subheadline)
                if let changeText {
                    Text(changeText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if let scale = WeightSummary.scale(for: window.points.map(\.shown)) {
                chart(scale: scale)
                SelectionText(window: window, kind: kind, selection: selection)
            } else {
                Text("No \(kind.title.lowercased()) readings in this range")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
        }
        .padding(.vertical, 4)
    }

    private func chart(scale: ClosedRange<Double>) -> some View {
        Chart {
            ForEach(window.points, id: \.date) { point in
                LineMark(x: .value("Day", point.date.noonDate), y: .value(kind.title, point.shown))
                    .interpolationMethod(lineArt ? .monotone : .linear)
                    .lineStyle(lineArt ? LineArt.stroke : StrokeStyle(lineWidth: 2))
                    .foregroundStyle(lineArt ? LineArt.ink : Color.accentColor)
                if lineArt {
                    // One open ring, where the line ends.
                    if point.date == window.points.last?.date { ring(point) }
                } else if window.points.count <= Self.mostDots {
                    PointMark(x: .value("Day", point.date.noonDate), y: .value(kind.title, point.shown))
                        .symbolSize(24)
                }
            }
        }
        // Not `chartXSelection`: in a List, a drag doesn't start one.
        .chartOverlay { proxy in
            SelectionOverlay(window: window, selection: selection, proxy: proxy)
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: scale)
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                if lineArt {
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(LineArt.hairline)
                } else {
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                }
                AxisValueLabel()
            }
        }
        .chartXAxis {
            // Never less than a day apart, or a short range would name a day
            // twice. Labels that would touch, as those with a year can, are
            // left out.
            AxisMarks(values: .automatic(minimumStride: 86_400, desiredCount: 4)) { value in
                if !lineArt { AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)) }
                if let date = value.as(Date.self) {
                    AxisValueLabel(
                        Format.monthDay(LocalDate(containing: date), today: window.lastDay),
                        collisionResolution: .greedy(minimumSpacing: 8))
                }
            }
        }
        .frame(height: 190)
        // Larger axis labels would be cut off. The value below the chart grows
        // with the text size.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Swift Charts speaks a summary of each stretch of the axis instead of
        // the labels on its marks, so each day gets an element here.
        .accessibilityChildren {
            HStack(spacing: 0) {
                ForEach(window.points, id: \.date) { point in
                    Rectangle()
                        .accessibilityLabel(Format.monthDay(point.date, today: window.lastDay))
                        .accessibilityValue(Format.reading(point.shown, kind: kind))
                }
            }
        }
    }

    private func ring(_ point: WeightPoint) -> some ChartContent {
        PointMark(x: .value("Day", point.date.noonDate), y: .value(kind.title, point.shown))
            .symbol { Ring() }
    }

    /// Half a day wider than the points at each end, so that a range of one day
    /// has a width.
    private var xDomain: ClosedRange<Date> {
        let halfDay: TimeInterval = 43_200
        return window.firstDay.noonDate.addingTimeInterval(-halfDay)...window.lastDay.noonDate.addingTimeInterval(halfDay)
    }

    /// Names the first reading in the range, which can be later than the
    /// range's first day. Nil with fewer than two readings.
    private var changeText: String? {
        guard let change = window.change, let first = window.points.first else { return nil }
        return Format.weightChange(change, kind: kind, from: first, today: window.lastDay)
    }
}

/// The day picked on one chart.
@MainActor @Observable
private final class WeightSelection {
    var day: LocalDate?

    /// Nil once the picked day has left the range or lost its reading.
    func point(in window: WeightWindow) -> WeightPoint? {
        day.flatMap { day in window.points.first { $0.date == day } }
    }
}

/// The picked day and its value, below the chart. With no day picked, the line
/// stays blank, so that picking one doesn't change the row's height.
private struct SelectionText: View {
    let window: WeightWindow
    let kind: WeightKind
    let selection: WeightSelection

    var body: some View {
        Text(text ?? " ")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .accessibilityHidden(text == nil)
    }

    private var text: String? {
        guard let point = selection.point(in: window) else { return nil }
        return "\(Format.monthDay(point.date, today: window.lastDay)): \(Format.reading(point.shown, kind: kind))"
    }
}

/// Picks a day by tap or drag, and marks it with a line and a dot. These are
/// drawn over the chart, not as marks in it: see `WeightChart.selection`.
private struct SelectionOverlay: View {
    let window: WeightWindow
    let selection: WeightSelection
    let proxy: ChartProxy
    @Environment(\.lineArt) private var lineArt

    var body: some View {
        GeometryReader { geometry in
            if let plotFrame = proxy.plotFrame {
                let plot = geometry[plotFrame]
                if let point = selection.point(in: window),
                   let x = proxy.position(forX: point.date.noonDate),
                   let y = proxy.position(forY: point.shown) {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.4))
                        .frame(width: 2, height: plot.height)
                        .position(x: plot.minX + x, y: plot.midY)
                    dot.position(x: plot.minX + x, y: plot.minY + y)
                }
                SidewaysPan { x in
                    // The last day dragged over stays selected.
                    if let day = day(atX: x, in: plot), day != selection.day { selection.day = day }
                }
                .onTapGesture { location in
                    // Tapping the selected day again clears it.
                    if let day = day(atX: location.x, in: plot) {
                        selection.day = selection.day == day ? nil : day
                    }
                }
            }
        }
    }

    @ViewBuilder private var dot: some View {
        if lineArt {
            Ring()
        } else {
            Circle().fill(Color.accentColor).frame(width: 9.5, height: 9.5)
        }
    }

    /// The day of the point nearest to `x`, the earlier one on a tie: points are
    /// oldest first, and `min` keeps the first. Beyond an edge of the plot, that
    /// is the point nearest to the edge.
    private func day(atX x: CGFloat, in plot: CGRect) -> LocalDate? {
        guard let date: Date = proxy.value(atX: min(max(x - plot.minX, 0), plot.width)) else { return nil }
        return window.points.min {
            abs($0.date.noonDate.timeIntervalSince(date)) < abs($1.date.noonDate.timeIntervalSince(date))
        }?.date
    }
}

/// The open ring that marks a reading in the line-art theme.
private struct Ring: View {
    @Environment(\.boxContrast) private var boxContrast

    var body: some View {
        Circle()
            .fill(LineArt.box(boxContrast))
            .stroke(LineArt.ink, style: LineArt.stroke)
            .frame(width: 10, height: 10)
    }
}

/// A clear area that reports where a sideways drag is. A drag that starts up or
/// down is left to the List, which a SwiftUI `DragGesture` could keep from
/// scrolling. `UIGestureRecognizerRepresentable` would need iOS 18.
private struct SidewaysPan: UIViewRepresentable {
    /// Called with the finger's x in this view, as the drag starts and moves.
    let onMove: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onMove: onMove) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.moved))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    /// The closure holds the chart's scale and points, which change with the range.
    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onMove = onMove
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onMove: (CGFloat) -> Void

        init(onMove: @escaping (CGFloat) -> Void) { self.onMove = onMove }

        @objc func moved(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .began || pan.state == .changed else { return }
            onMove(pan.location(in: pan.view).x)
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
