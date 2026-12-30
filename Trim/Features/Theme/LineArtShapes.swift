import SwiftUI

/// The place setting of the app icon, drawn as the day's calories: the line
/// leaves the fork and goes round the rim of the plate as food is logged,
/// closing at the goal. Past the goal, the inner ring starts to fill too.
struct PlateGauge<Center: View>: View {
    /// Food as a part of the day's budget; nil with no goal.
    let progress: Double?
    @ViewBuilder let center: Center

    var body: some View {
        ZStack {
            PlateRing(radius: PlateGeometry.innerRadius).stroke(LineArt.hairline, style: LineArt.stroke)
            PlateRing(radius: PlateGeometry.outerRadius).stroke(LineArt.faint, style: LineArt.stroke)
            PlateRing(radius: PlateGeometry.outerRadius)
                .trim(from: 0, to: min(max(progress ?? 0, 0), 1))
                .stroke(LineArt.ink, style: Self.drawn)
            PlateRing(radius: PlateGeometry.innerRadius)
                .trim(from: 0, to: min(max((progress ?? 0) - 1, 0), 1))
                .stroke(LineArt.ink, style: Self.drawn)
            Cutlery().stroke(LineArt.ink, style: Self.drawn)
            center.frame(width: 78)
        }
        .aspectRatio(PlateGeometry.box.width / PlateGeometry.box.height, contentMode: .fit)
        .animation(.easeInOut(duration: 0.7), value: progress)
    }

    private static var drawn: StrokeStyle { StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round) }
}

/// Coordinates of the 1024-point app icon.
private enum PlateGeometry {
    static let box = CGRect(x: 172, y: 238, width: 680, height: 548)
    static let center = CGPoint(x: 512, y: 522)
    static let outerRadius: CGFloat = 235
    static let innerRadius: CGFloat = 152

    static func transform(to rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width / box.width, rect.height / box.height)
        return CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -box.midX, y: -box.midY)
    }
}

/// A ring of the plate, clockwise from where the fork's line joins the rim,
/// and left open a little before it gets back there.
private struct PlateRing: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addArc(
                center: PlateGeometry.center, radius: radius,
                startAngle: .degrees(188), endAngle: .degrees(188 + 346), clockwise: false)
        }
        .applying(PlateGeometry.transform(to: rect))
    }
}

/// The fork, whose line runs into the rim at the left, and the knife, whose
/// line leaves it at the lower right.
private struct Cutlery: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x, y: y)) }
            func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
            func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
                path.addCurve(
                    to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: c, y: d))
            }

            // Fork: the open end of the neck, up round the tines, down the
            // handle, and across to the rim.
            move(212, 542)
            curve(213, 500, 214, 470, 205, 448)
            curve(198, 430, 181, 428, 181, 395)
            curve(181, 360, 185, 320, 188, 290)
            curve(189, 277, 196, 277, 195, 290)
            line(193, 370)
            curve(193, 389, 203, 389, 203, 370)
            line(207, 290)
            curve(207, 277, 213, 277, 213, 290)
            line(212, 370)
            curve(212, 389, 222, 389, 222, 370)
            line(224, 290)
            curve(224, 277, 230, 277, 230, 290)
            line(231, 370)
            curve(231, 389, 241, 389, 241, 370)
            line(240, 290)
            curve(240, 277, 247, 277, 248, 290)
            curve(251, 320, 255, 360, 255, 395)
            curve(255, 428, 229, 430, 227, 465)
            curve(224, 520, 228, 585, 234, 632)
            curve(240, 680, 245, 700, 245, 730)
            curve(244, 791, 196, 791, 196, 725)
            curve(197, 680, 205, 620, 217, 598)
            curve(232, 570, 261, 556, 270, 535)
            curve(276, 521, 276, 505, 279, 489)

            // Knife: the open end of the blade, over its tip, down the handle,
            // and back round to the rim.
            move(828, 513)
            curve(833, 490, 831, 440, 832, 400)
            line(834, 272)
            curve(834, 240, 815, 240, 805, 262)
            curve(785, 300, 781, 380, 781, 420)
            curve(781, 460, 783, 485, 789, 498)
            curve(795, 508, 806, 512, 809, 535)
            curve(812, 580, 800, 650, 797, 700)
            curve(795, 740, 794, 778, 820, 778)
            curve(846, 778, 845, 740, 842, 705)
            curve(838, 660, 831, 630, 831, 590)
            curve(829, 555, 832, 531, 805, 531)
            curve(765, 531, 745, 570, 730, 605)
            curve(719, 631, 708, 652, 693, 671)
        }
        .applying(PlateGeometry.transform(to: rect))
    }
}

/// The line under a section's heading, with the loop that joins the fork and
/// knife in the Day icon. Draws nothing in the standard theme.
struct LineArtRule: View {
    @Environment(\.lineArt) private var lineArt

    var body: some View {
        if lineArt {
            LoopedLine()
                .stroke(LineArt.ink, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                .frame(height: 18)
                .padding(.top, -4)
                .accessibilityHidden(true)
        }
    }
}

private struct LoopedLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            let y = rect.maxY - 1
            let x = rect.maxX - 48
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: x - 26, y: y))
            path.addLoop(x: x, y: y, top: rect.minY + 1)
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
    }
}

/// The heading of a section whose rows are in a box: `content`, then the loop on
/// the box's top edge. The rows need `boxedRow(isFirst:isLast:)`. In
/// the standard theme it is only the content.
struct BoxedSectionHeader<Content: View>: View {
    @Environment(\.lineArt) private var lineArt
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Group { content }
                .padding(.horizontal, lineArt ? 20 : 0)
            SectionBoxLoop()
        }
        // Sets the heading apart from the box above it.
        .padding(.top, lineArt ? 10 : 0)
        .lineArtHeader()
        // As wide as the rows and touching them, so the loop meets the box.
        .listRowInsets(lineArt ? EdgeInsets() : nil)
    }
}

/// The header of a boxed section with no title: only the loop, which closes the
/// top of its box. No header at all in the standard theme, or it would add a
/// space.
struct UntitledBoxHeader: View {
    @Environment(\.lineArt) private var lineArt

    var body: some View {
        if lineArt {
            BoxedSectionHeader { EmptyView() }
                // A form centres a header shorter than its minimum height,
                // about 28 points, which would lift the loop off the box.
                .frame(minHeight: 32, alignment: .bottom)
        }
    }
}

extension View {
    /// Draws this list row's part of the box round its section. Goes last:
    /// `swipeActions` and the like would hide it. Does nothing in the standard
    /// theme.
    func boxedRow(isFirst: Bool, isLast: Bool) -> some View {
        modifier(BoxedRow(isFirst: isFirst, isLast: isLast))
    }
}

private struct BoxedRow: ViewModifier {
    @Environment(\.lineArt) private var lineArt
    let isFirst: Bool
    let isLast: Bool

    func body(content: Content) -> some View {
        // Nil keeps the system's background.
        content.listRowBackground(lineArt ? SectionBoxEdge(isFirst: isFirst, isLast: isLast) : nil)
    }
}

/// The outline round a section's rows. Each row draws its own part as its
/// background, so that the box grows with the list; `SectionBoxLoop`, in the
/// heading, draws the loop on its top edge.
private struct SectionBoxEdge: View {
    @Environment(\.boxContrast) private var boxContrast
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        SectionBoxOutline(isFirst: isFirst, isLast: isLast)
            .stroke(LineArt.ink, style: SectionBox.stroke)
            // Not the whole row, which can reach outside the corners.
            .background(SectionBoxFill(isFirst: isFirst, isLast: isLast).fill(LineArt.box(boxContrast)))
            .accessibilityHidden(true)
    }
}

/// The loop on the top edge of the box. Draws nothing in the standard theme.
private struct SectionBoxLoop: View {
    @Environment(\.lineArt) private var lineArt

    var body: some View {
        if lineArt {
            Loop()
                .stroke(LineArt.ink, style: SectionBox.stroke)
                .frame(height: 18)
                .padding(.top, -4)
                .accessibilityHidden(true)
        }
    }

    private struct Loop: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                let x = rect.maxX - SectionBox.loopInset
                // The top edge is drawn just inside the first row.
                let y = rect.maxY + SectionBox.lineInset
                path.move(to: CGPoint(x: x - SectionBox.loopHalfWidth, y: y))
                path.addLoop(x: x, y: y, top: rect.minY + 1)
            }
        }
    }
}

private enum SectionBox {
    static let stroke = StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
    /// Keeps the whole line inside the row, which clips it.
    static let lineInset: CGFloat = 0.6
    /// No smaller than the list's own corners, which would clip the line.
    static let cornerRadius: CGFloat = 26
    /// From the right edge to the middle of the loop: clear of the corner.
    static let loopInset: CGFloat = 68
    static let loopHalfWidth: CGFloat = 26

    /// The part of the row inside the line, and the radius of its corners.
    static func frame(in rect: CGRect, isFirst: Bool, isLast: Bool) -> (rect: CGRect, radius: CGFloat) {
        let top = isFirst ? rect.minY + lineInset : rect.minY
        let bottom = isLast ? rect.maxY - lineInset : rect.maxY
        let frame = CGRect(x: rect.minX + lineInset, y: top, width: rect.width - 2 * lineInset, height: bottom - top)
        return (frame, min(cornerRadius, frame.height / (isFirst && isLast ? 2 : 1)))
    }
}

/// The inside of `SectionBoxOutline`.
private struct SectionBoxFill: Shape {
    let isFirst: Bool
    let isLast: Bool

    func path(in rect: CGRect) -> Path {
        let (frame, radius) = SectionBox.frame(in: rect, isFirst: isFirst, isLast: isLast)
        let top = isFirst ? radius : 0, bottom = isLast ? radius : 0
        return Path(
            roundedRect: frame,
            cornerRadii: RectangleCornerRadii(
                topLeading: top, bottomLeading: bottom, bottomTrailing: bottom, topTrailing: top),
            style: .circular)
    }
}

private struct SectionBoxOutline: Shape {
    let isFirst: Bool
    let isLast: Bool

    func path(in rect: CGRect) -> Path {
        Path { path in
            let (frame, radius) = SectionBox.frame(in: rect, isFirst: isFirst, isLast: isLast)
            let (left, right, top, bottom) = (frame.minX, frame.maxX, frame.minY, frame.maxY)
            let loop = rect.maxX - SectionBox.loopInset

            // Down the left side, from the loop when there is a top edge.
            if isFirst {
                path.move(to: CGPoint(x: loop - SectionBox.loopHalfWidth, y: top))
                path.addArc(
                    tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: left, y: bottom), radius: radius)
            } else {
                path.move(to: CGPoint(x: left, y: top))
            }
            // Along the bottom, or straight on into the next row.
            if isLast {
                path.addArc(
                    tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: right, y: bottom), radius: radius)
                path.addArc(
                    tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: top), radius: radius)
            } else {
                path.addLine(to: CGPoint(x: left, y: bottom))
                path.move(to: CGPoint(x: right, y: bottom))
            }
            // Up the right side, and back to the loop.
            if isFirst {
                path.addArc(
                    tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: left, y: top), radius: radius)
                path.addLine(to: CGPoint(x: loop + SectionBox.loopHalfWidth, y: top))
            } else {
                path.addLine(to: CGPoint(x: right, y: top))
            }
        }
    }
}

private extension Path {
    /// From 26 points left of `x` on the line at `y`, over a loop up to `top`,
    /// to 26 points right of it.
    mutating func addLoop(x: CGFloat, y: CGFloat, top: CGFloat) {
        addCurve(
            to: CGPoint(x: x, y: top),
            control1: CGPoint(x: x + 10, y: y), control2: CGPoint(x: x + 15, y: top))
        addCurve(
            to: CGPoint(x: x + 26, y: y),
            control1: CGPoint(x: x - 15, y: top), control2: CGPoint(x: x - 10, y: y))
    }
}

/// The week as one line that runs along the axis and up and over each day,
/// like the tines of the fork. The days to come are still faint.
struct WeekLine: View {
    struct Bar {
        let x: CGFloat
        let top: CGFloat
        let isFuture: Bool
    }

    let bars: [Bar]
    let plot: CGRect
    var halfWidth: CGFloat = 12

    var body: some View {
        let split = bars.firstIndex(where: \.isFuture) ?? bars.count
        let joint = split == 0 ? plot.minX : split == bars.count ? plot.maxX : (bars[split - 1].x + bars[split].x) / 2
        ZStack {
            line(bars[split...], from: joint, to: plot.maxX).stroke(LineArt.ink.opacity(0.35), style: LineArt.stroke)
            line(bars[..<split], from: plot.minX, to: joint).stroke(LineArt.ink, style: LineArt.stroke)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func line(_ bars: ArraySlice<Bar>, from start: CGFloat, to end: CGFloat) -> Path {
        Path { path in
            guard end > start else { return }
            let base = plot.maxY
            path.move(to: CGPoint(x: start, y: base))
            for bar in bars where base - bar.top > 1 {
                let height = base - bar.top
                let foot = min(5, height / 2)
                let cap = min(halfWidth - 0.5, height / 2)
                let left = bar.x - halfWidth, right = bar.x + halfWidth
                path.addArc(
                    tangent1End: CGPoint(x: left, y: base), tangent2End: CGPoint(x: left, y: bar.top), radius: foot)
                path.addArc(
                    tangent1End: CGPoint(x: left, y: bar.top), tangent2End: CGPoint(x: right, y: bar.top), radius: cap)
                path.addArc(
                    tangent1End: CGPoint(x: right, y: bar.top), tangent2End: CGPoint(x: right, y: base), radius: cap)
                path.addArc(
                    tangent1End: CGPoint(x: right, y: base), tangent2End: CGPoint(x: right + 20, y: base), radius: foot)
            }
            path.addLine(to: CGPoint(x: end, y: base))
        }
    }
}
