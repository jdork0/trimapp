import SwiftUI
import UIKit

/// The one colour of the line-art theme, for what can be tapped: a vivid
/// blue, or a colour picked in Settings.
enum AccentColour {
    /// The `UserDefaults` key. Holds the picked colour as "RRGGBB"; empty for
    /// the default.
    static let key = "accentColour"

    /// Saturated, and between ink and paper in lightness, so that it stands
    /// apart from both: a darker blue nears the ink.
    static let standard = (light: RGB(hex: 0x0066CC), dark: RGB(hex: 0x5CB0FF))

    /// The background of the theme (`LineArt.paper`).
    static let paper = (light: RGB(hex: 0xF9F9F5), dark: RGB(hex: 0x0E0E0D))

    /// The least contrast with the paper. 4.5 is the usual minimum for text;
    /// in the dark, a colour that low looks dull.
    static let leastContrast = (light: 4.5, dark: 7.0)

    /// The colours for light and dark. A picked colour that would be hard to
    /// read on the paper is darkened or lightened until it isn't.
    static func pair(for stored: String) -> (light: RGB, dark: RGB) {
        guard let picked = RGB(string: stored) else { return standard }
        return (
            picked.readable(on: paper.light, contrast: leastContrast.light),
            picked.readable(on: paper.dark, contrast: leastContrast.dark))
    }

    static func color(for stored: String) -> Color {
        let pair = pair(for: stored)
        return LineArt.dynamic(light: pair.light, dark: pair.dark)
    }
}

/// An sRGB colour, with components from 0 to 1.
struct RGB: Equatable {
    var red, green, blue: Double

    init(red: Double, green: Double, blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    init(hex: UInt32) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// From "RRGGBB".
    init?(string: String) {
        guard string.count == 6, let hex = UInt32(string, radix: 16) else { return nil }
        self.init(hex: hex)
    }

    /// Colours outside sRGB, which the picker offers, are brought to its edge.
    init(_ color: Color) {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        self.init(red: min(max(red, 0), 1), green: min(max(green, 0), 1), blue: min(max(blue, 0), 1))
    }

    var string: String {
        [red, green, blue].map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }

    var uiColor: UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: 1)
    }

    /// The WCAG contrast ratio, from 1 to 21.
    func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The colour itself if it has the contrast, or else the closest mix with
    /// black (on a light background) or white (on a dark one) that does.
    func readable(on background: RGB, contrast least: Double) -> RGB {
        guard contrast(with: background) < least else { return self }
        let end: Double = background.luminance > 0.5 ? 0 : 1
        var (low, high) = (0.0, 1.0)
        for _ in 0..<20 {
            let middle = (low + high) / 2
            if mixed(with: end, by: middle).contrast(with: background) < least { low = middle } else { high = middle }
        }
        return mixed(with: end, by: high)
    }

    private func mixed(with end: Double, by part: Double) -> RGB {
        RGB(red: red + (end - red) * part, green: green + (end - green) * part, blue: blue + (end - blue) * part)
    }

    private var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

/// The Settings rows for the accent colour: a colour well and, once a colour
/// is picked, a way back to the default.
struct AccentColourPicker: View {
    @AppStorage(AccentColour.key) private var stored = ""

    var body: some View {
        ColorPicker("Accent colour", selection: selection, supportsOpacity: false)
        if !stored.isEmpty {
            Button("Use the default blue") { stored = "" }
                .lineArtAction()
        }
    }

    /// Shows the colour as picked, not as adjusted for light or dark.
    private var selection: Binding<Color> {
        Binding(
            get: { Color((RGB(string: stored) ?? AccentColour.standard.light).uiColor) },
            set: { stored = RGB($0).string })
    }
}

extension View {
    /// For a menu picker on the Settings screen, which otherwise keeps the old
    /// accent until the screen is opened again.
    func redrawnWithAccent() -> some View {
        modifier(RedrawnWithAccent())
    }
}

private struct RedrawnWithAccent: ViewModifier {
    @AppStorage(AccentColour.key) private var stored = ""

    func body(content: Content) -> some View {
        content.id(stored)
    }
}
