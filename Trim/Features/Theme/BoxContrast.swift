import SwiftUI

/// How far the boxes of the line-art theme stand out from the page behind
/// them, set with a slider in Settings: from 0, where both are paper, to 1.
enum BoxContrast {
    /// The `UserDefaults` key.
    static let key = "boxContrast"

    /// About the contrast of the standard theme.
    static let standard = 0.5

    typealias Pair = (light: RGB, dark: RGB)

    /// The background of the screen.
    static func page(_ contrast: Double) -> Pair {
        (
            colour(contrast, standard: RGB(hex: 0xF2F2EE), strongest: RGB(hex: 0xE5E5E1), from: AccentColour.paper.light),
            colour(contrast, standard: RGB(hex: 0x000000), strongest: RGB(hex: 0x000000), from: AccentColour.paper.dark))
    }

    /// The background of the rows. It moves as well as the page: paper is too
    /// near white, and to black, for one of them alone to give the contrast.
    static func box(_ contrast: Double) -> Pair {
        (
            colour(contrast, standard: RGB(hex: 0xFFFFFF), strongest: RGB(hex: 0xFFFFFF), from: AccentColour.paper.light),
            colour(contrast, standard: RGB(hex: 0x1C1C1B), strongest: RGB(hex: 0x262625), from: AccentColour.paper.dark))
    }

    /// From `paper` at 0, through `standard`, to `strongest` at 1.
    private static func colour(_ contrast: Double, standard: RGB, strongest: RGB, from paper: RGB) -> RGB {
        let contrast = min(max(contrast, 0), 1)
        return contrast <= Self.standard
            ? paper.mixed(with: standard, by: contrast / Self.standard)
            : standard.mixed(with: strongest, by: (contrast - Self.standard) / (1 - Self.standard))
    }
}

extension LineArt {
    static func page(_ contrast: Double) -> Color {
        let pair = BoxContrast.page(contrast)
        return dynamic(light: pair.light, dark: pair.dark)
    }

    static func box(_ contrast: Double) -> Color {
        let pair = BoxContrast.box(contrast)
        return dynamic(light: pair.light, dark: pair.dark)
    }
}

extension EnvironmentValues {
    /// The contrast picked for the line-art theme. In the environment so that
    /// open screens are redrawn as the slider moves.
    @Entry var boxContrast = BoxContrast.standard
}

/// The Settings row for the contrast. The steps make both ends and the default
/// easy to set exactly.
struct BoxContrastSlider: View {
    @AppStorage(BoxContrast.key) private var contrast = BoxContrast.standard

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Box contrast").accessibilityHidden(true)
            Slider(value: $contrast, in: 0...1, step: 0.1) { Text("Box contrast") }
                .accessibilityValue(contrast.formatted(.percent.precision(.fractionLength(0))))
        }
        .boxedRow(isFirst: false, isLast: false)
    }
}
