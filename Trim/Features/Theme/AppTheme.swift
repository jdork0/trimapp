import SwiftUI
import UIKit

/// The look of the whole app, picked in Settings. `lineArt` follows the app
/// icon: one thin ink line, with open ends and loops. Its boxes are filled, and
/// stand out from the page by `BoxContrast`; at 0, both are paper. `standard`
/// is the system look.
enum AppTheme: String, CaseIterable, Identifiable {
    case lineArt, standard

    /// The theme until one is picked, and after a factory reset.
    static let initial = lineArt

    /// The `UserDefaults` key.
    static let key = "theme"

    /// The `UserDefaults` key for whether Day shows the plate in the line-art
    /// theme. On until it is turned off.
    static let showPlateKey = "showPlate"

    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .lineArt: "Line art"
        }
    }
}

/// The colours and line widths of the line-art theme, sampled from the light
/// and dark app icons.
enum LineArt {
    static let ink = dynamic(light: RGB(hex: 0x1C1C1A), dark: RGB(hex: 0xF3F0E6))
    /// Text on a filled button. `page` and `box` are the backgrounds.
    static let paper = dynamic(light: AccentColour.paper.light, dark: AccentColour.paper.dark)
    /// A line not drawn yet: the rest of the plate's rim, the days to come.
    static let faint = ink.opacity(0.2)
    static let hairline = ink.opacity(0.14)

    static let stroke = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)

    static func dynamic(light: RGB, dark: RGB) -> Color {
        Color(UIColor { ($0.userInterfaceStyle == .dark ? dark : light).uiColor })
    }
}

extension EnvironmentValues {
    /// Whether the line-art theme is on.
    @Entry var lineArt = false
}

extension View {
    /// Applies the theme picked in Settings to every screen and sheet inside.
    func appTheme() -> some View {
        modifier(ThemeModifier())
    }

    /// A section heading in ink rather than the system's grey. Does nothing in
    /// the standard theme.
    func lineArtHeader() -> some View {
        modifier(HeaderInk())
    }

    /// Heavier text for a button that is only words, or words and a symbol, so
    /// that its colour shows. Does nothing in the standard theme.
    func lineArtAction() -> some View {
        modifier(ActionWeight())
    }

    /// Paper-coloured text on a filled button: white is hard to read on the
    /// pale accent in the dark. Does nothing in the standard theme, or while
    /// the button is disabled, when it has no fill for paper to show on.
    func lineArtFilledLabel() -> some View {
        modifier(FilledLabel())
    }
}

private struct ThemeModifier: ViewModifier {
    @AppStorage(AppTheme.key) private var theme = AppTheme.initial
    @AppStorage(AccentColour.key) private var accent = ""
    @AppStorage(BoxContrast.key) private var boxContrast = BoxContrast.standard
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        // Read when a navigation bar is made, so set before the new screens.
        let _ = Self.styleNavigationTitles(theme, textSize: textSize)
        Group {
            switch theme {
            case .standard:
                content
            case .lineArt:
                content
                    .environment(\.lineArt, true)
                    .environment(\.boxContrast, boxContrast)
                    .tint(AccentColour.color(for: accent, boxContrast: boxContrast))
                    .fontDesign(.rounded)
                    .toggleStyle(LineArtToggleStyle())
            }
        }
    }

    private static func styleNavigationTitles(_ theme: AppTheme, textSize: DynamicTypeSize) {
        let bar = UINavigationBar.appearance()
        guard theme == .lineArt else {
            bar.titleTextAttributes = nil
            bar.largeTitleTextAttributes = nil
            return
        }
        // The bar's height is fixed, so its title is too, as in the system look.
        bar.titleTextAttributes = [.font: rounded(17, weight: .medium)]
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(textSize))
        let large = UIFont.preferredFont(forTextStyle: .largeTitle, compatibleWith: traits).pointSize
        bar.largeTitleTextAttributes = [.font: rounded(large, weight: .light)]
    }

    private static func rounded(_ size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? font
    }
}

/// The Settings rows for the look of the app: the theme and, for line art,
/// its accent colour, the contrast of its boxes and whether Day shows the
/// plate. The rows fill a boxed section.
struct ThemePicker: View {
    @AppStorage(AppTheme.key) private var theme = AppTheme.initial
    @AppStorage(AppTheme.showPlateKey) private var showPlate = true

    var body: some View {
        Picker("Theme", selection: $theme) {
            ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
        }
        .redrawnWithAccent()
        .boxedRow(isFirst: true, isLast: false)
        if theme == .lineArt {
            AccentColourPicker()
            BoxContrastSlider()
            Toggle("Show plate", isOn: $showPlate)
                .boxedRow(isFirst: false, isLast: true)
        }
    }
}

// MARK: Containers

/// A `List` in the page and box colours of the line-art theme.
struct ThemedList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        List { ThemedRows { content } }.modifier(PageBackground())
    }
}

/// A `Form` in the page and box colours of the line-art theme.
struct ThemedForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { ThemedRows { content } }.modifier(PageBackground())
    }
}

private struct ThemedRows<Content: View>: View {
    @Environment(\.lineArt) private var lineArt
    @Environment(\.boxContrast) private var boxContrast
    @ViewBuilder let content: Content

    var body: some View {
        if lineArt {
            Group { content }
                .listRowBackground(LineArt.box(boxContrast))
                .listRowSeparatorTint(LineArt.hairline)
        } else {
            content
        }
    }
}

private struct HeaderInk: ViewModifier {
    @Environment(\.lineArt) private var lineArt

    func body(content: Content) -> some View {
        if lineArt {
            content.foregroundStyle(LineArt.ink).fontWeight(.regular)
        } else {
            content
        }
    }
}

private struct ActionWeight: ViewModifier {
    @Environment(\.lineArt) private var lineArt

    func body(content: Content) -> some View {
        content.fontWeight(lineArt ? .semibold : nil)
    }
}

private struct FilledLabel: ViewModifier {
    @Environment(\.lineArt) private var lineArt
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if lineArt, isEnabled {
            content.foregroundStyle(LineArt.paper)
        } else {
            content
        }
    }
}

private struct PageBackground: ViewModifier {
    @Environment(\.lineArt) private var lineArt
    @Environment(\.boxContrast) private var boxContrast

    func body(content: Content) -> some View {
        if lineArt {
            content
                .scrollContentBackground(.hidden)
                .background(LineArt.page(boxContrast))
                .listSectionSpacing(.compact)
                .contentMargins(.top, 8, for: .scrollContent)
        } else {
            content
        }
    }
}

// MARK: Controls

/// A switch drawn as an outline: an open ring when off, a filled one when on.
/// The system switch would put its white knob on an ivory track in the dark.
private struct LineArtToggleStyle: ToggleStyle {
    private func color(_ configuration: Configuration) -> AnyShapeStyle {
        configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(LineArt.ink.opacity(0.45))
    }

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            Button {
                withAnimation(.snappy(duration: 0.2)) { configuration.isOn.toggle() }
            } label: {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().stroke(color(configuration), style: LineArt.stroke)
                    Circle()
                        .fill(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear))
                        .stroke(color(configuration), style: LineArt.stroke)
                        .padding(5)
                }
                .frame(width: 50, height: 28)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}
