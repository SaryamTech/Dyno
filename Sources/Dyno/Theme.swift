import AppKit
import DynoCore
import SwiftUI

enum DynoPalette {
    static let ink = Color.primary
    /// Labels and details. At least 4.5:1 on the canvas and on every surface drawn on it, in both appearances.
    static let secondary = Color(secondaryInk)
    static let secondaryInk = DynoInk(solid: adaptive(light: 0.36, dark: 0.62, lightContrast: 0.2, darkContrast: 0.8), glass: adaptive(light: 0.26, dark: 0.86, lightContrast: 0.1, darkContrast: 0.95))
    /// Reserved for something that needs attention, always together with a symbol. Never the accent.
    static let warning = Color(warningInk)
    static let warningInk = DynoInk(solid: pair(light: (0.61, 0.29, 0), dark: (1, 0.62, 0.04)), glass: pair(light: (0.46, 0.2, 0), dark: (1, 0.72, 0.3)))
    static let critical = Color(criticalInk)
    static let criticalInk = DynoInk(solid: pair(light: (0.77, 0.13, 0.12), dark: (1, 0.42, 0.39)), glass: pair(light: (0.6, 0.06, 0.06), dark: (1, 0.66, 0.63)))
    /// The fill of a button that destroys something. White text on it reaches 5:1.
    static let destructive = Color(.sRGB, red: 0.80, green: 0.16, blue: 0.16, opacity: 1)
    /// The body of a card, always with a hairline around it: see `dynoSurface`.
    static let surface = layer(light: 0.04, dark: 0.085)
    static let elevated = layer(light: 0.075, dark: 0.13)
    static let hairline = layer(light: 0.10, dark: 0.13)
    static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        NSColor(white: isDark(appearance) ? 0 : 0.98, alpha: 1)
    })

    /// Ink over the canvas. The same share of white on black is much harder to see than black on white.
    private static func layer(light: CGFloat, dark: CGFloat) -> Color { Color(nsColor: NSColor(name: nil) { isDark($0) ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light) }) }
    private static func isDark(_ appearance: NSAppearance) -> Bool { appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    private static func pair(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { let color = isDark($0) ? dark : light; return NSColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1) }
    }
    private static func adaptive(light: CGFloat, dark: CGFloat, lightContrast: CGFloat, darkContrast: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua?: return NSColor(white: dark, alpha: 1)
            case .accessibilityHighContrastAqua?: return NSColor(white: lightContrast, alpha: 1)
            case .accessibilityHighContrastDarkAqua?: return NSColor(white: darkContrast, alpha: 1)
            default: return NSColor(white: light, alpha: 1)
            }
        }
    }
}

extension AccentColor {
    var swiftUIColor: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }
}

struct DynoAccentTheme: Equatable {
    let color: Color
    let foreground: Color

    init(selection: AccentColor, scheme: ColorScheme, glass: DynoGlass? = nil) {
        let ground = glass?.ground(scheme)
        let surface = ground.map { AccentColor(red: $0, green: $0, blue: $0) } ?? (scheme == .dark ? AccentColor(hex: 0x171717) : AccentColor(hex: 0xE5E5E5))
        let readable = selection.readable(on: surface)
        color = readable.swiftUIColor
        foreground = readable.foreground.swiftUIColor
    }
}

private struct DynoAccentKey: EnvironmentKey {
    static let defaultValue = DynoAccentTheme(selection: .hotRed, scheme: .dark)
}

private struct ReducesMotionKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Reduce Motion of macOS or of Dyno.
    var dynoReducesMotion: Bool {
        get { self[ReducesMotionKey.self] }
        set { self[ReducesMotionKey.self] = newValue }
    }
    var dynoAccent: DynoAccentTheme {
        get { self[DynoAccentKey.self] }
        set { self[DynoAccentKey.self] = newValue }
    }
}

extension IslandAppearance {
    var title: String { rawValue.capitalized }
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Publishes only when visual theme settings change, so 1 Hz clock ticks and hover changes never invalidate every window's root.
@MainActor final class DynoThemeState: ObservableObject {
    struct Snapshot: Equatable {
        var appearance: IslandAppearance
        var accentColor: AccentColor
        var glass: Bool
        var frosting: Double
        var reduceMotion: Bool
        var islandGlassy: Bool
    }
    @Published private(set) var snapshot: Snapshot
    init(_ preferences: Preferences, islandGlassy: Bool = false) {
        snapshot = Snapshot(appearance: preferences.appearance, accentColor: preferences.accentColor, glass: preferences.glass, frosting: preferences.frosting, reduceMotion: preferences.reduceMotion, islandGlassy: islandGlassy)
    }
    func sync(_ preferences: Preferences, islandGlassy: Bool) {
        let next = Snapshot(appearance: preferences.appearance, accentColor: preferences.accentColor, glass: preferences.glass, frosting: preferences.frosting, reduceMotion: preferences.reduceMotion, islandGlassy: islandGlassy)
        if snapshot != next { snapshot = next }
    }
}

struct DynoThemedRoot<Content: View>: View {
    private enum Source { case theme(DynoThemeState, Bool), store((DynoStore) -> Bool) }
    private let source: Source
    private let content: Content

    /// Fast path: observes only `DynoThemeState`, avoiding redraws when unrelated store fields tick.
    init(theme: DynoThemeState, island: Bool = false, @ViewBuilder content: () -> Content) {
        source = .theme(theme, island)
        self.content = content()
    }
    /// Compatibility path for previews and offscreen renders that supply only `@EnvironmentObject var store`.
    init(glassy: @escaping (DynoStore) -> Bool = { _ in true }, @ViewBuilder content: () -> Content) {
        source = .store(glassy)
        self.content = content()
    }
    var body: some View {
        switch source {
        case .theme(let theme, let island):
            ThemeRootBody(theme: theme, island: island, content: content)
        case .store(let glassy):
            StoreRootBody(glassy: glassy, content: content)
        }
    }
}

private struct ThemeRootBody<Content: View>: View {
    @ObservedObject var theme: DynoThemeState
    let island: Bool
    let content: Content
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var snap: DynoThemeState.Snapshot { theme.snapshot }
    private var glass: DynoGlass? {
        snap.glass && !reducesTransparency && contrast == .standard && (!island || snap.islandGlassy) ? DynoGlass(frosting: snap.frosting) : nil
    }
    private var scheme: ColorScheme {
        switch snap.appearance {
        case .system: return systemScheme
        case .light: return .light
        case .dark: return .dark
        }
    }
    var body: some View {
        let glass = glass, accent = DynoAccentTheme(selection: snap.accentColor, scheme: scheme, glass: glass)
        content.environment(\.colorScheme, scheme)
            .environment(\.dynoAccent, accent).environment(\.dynoGlass, glass)
            .environment(\.dynoReducesMotion, systemReduceMotion || snap.reduceMotion)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(DynoPalette.ink)
            .tint(accent.color)
    }
}

private struct StoreRootBody<Content: View>: View {
    @EnvironmentObject private var store: DynoStore
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let glassy: (DynoStore) -> Bool
    let content: Content
    private var glass: DynoGlass? {
        store.state.preferences.glass && !reducesTransparency && contrast == .standard && glassy(store) ? DynoGlass(frosting: store.state.preferences.frosting) : nil
    }
    private var scheme: ColorScheme {
        switch store.state.preferences.appearance {
        case .system: return systemScheme
        case .light: return .light
        case .dark: return .dark
        }
    }
    var body: some View {
        let glass = glass, theme = DynoAccentTheme(selection: store.state.preferences.accentColor, scheme: scheme, glass: glass)
        content.environment(\.colorScheme, scheme)
            .environment(\.dynoAccent, theme).environment(\.dynoGlass, glass)
            .environment(\.dynoReducesMotion, systemReduceMotion || store.state.preferences.reduceMotion)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(DynoPalette.ink)
            .tint(theme.color)
    }
}

struct IslandSilhouette: Shape {
    var shoulder: CGFloat
    var radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(shoulder, radius) }
        set { shoulder = newValue.first; radius = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        let shoulder = min(max(0, shoulder), rect.height / 2, rect.width / 4)
        let radius = min(max(0, radius), rect.height / 2, (rect.width - shoulder * 2) / 2)
        guard shoulder > 0 else {
            return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.maxX - shoulder, y: rect.minY + shoulder), control1: CGPoint(x: rect.maxX - shoulder * 0.552, y: rect.minY), control2: CGPoint(x: rect.maxX - shoulder, y: rect.minY + shoulder * 0.448))
        path.addLine(to: CGPoint(x: rect.maxX - shoulder, y: rect.maxY - radius))
        path.addCurve(to: CGPoint(x: rect.maxX - shoulder - radius, y: rect.maxY), control1: CGPoint(x: rect.maxX - shoulder, y: rect.maxY - radius * 0.448), control2: CGPoint(x: rect.maxX - shoulder - radius * 0.448, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + shoulder + radius, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.minX + shoulder, y: rect.maxY - radius), control1: CGPoint(x: rect.minX + shoulder + radius * 0.448, y: rect.maxY), control2: CGPoint(x: rect.minX + shoulder, y: rect.maxY - radius * 0.448))
        path.addLine(to: CGPoint(x: rect.minX + shoulder, y: rect.minY + shoulder))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.minY), control1: CGPoint(x: rect.minX + shoulder, y: rect.minY + shoulder * 0.448), control2: CGPoint(x: rect.minX + shoulder * 0.552, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// The keyboard focus cue of the island. It follows the shape of the control and stays clear of the edges, where the system ring would be cut off.
private struct FocusCue: ViewModifier {
    let radius, outset: CGFloat
    @FocusState private var focused: Bool
    @Environment(\.dynoAccent) private var accent
    func body(content: Content) -> some View {
        content.focused($focused).overlay {
            if focused {
                CueShape(radius: radius + outset - 1).stroke(accent.color, lineWidth: 2).padding(1 - outset)
                    .background(ScrollIntoView()).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// A rounded rectangle that becomes a capsule or a circle where the control is small.
private struct CueShape: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let half = min(rect.width, rect.height) / 2
        return Path(roundedRect: rect, cornerRadius: min(radius, half), style: radius < half * 0.7 ? .continuous : .circular)
    }
}

private struct ScrollIntoView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { FocusAnchor() }
    func updateNSView(_ view: NSView, context: Context) {}
}
/// Lies behind the outline of the focused control and scrolls the page to it.
final class FocusAnchor: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Its size is known after this layout pass.
        DispatchQueue.main.async { [weak self] in if let self, window != nil { scrollToVisible(bounds.insetBy(dx: 0, dy: -18)) } }
    }
}

extension View {
    /// The one look of cards, tiles and fields: a surface with a hairline.
    func dynoSurface(radius: CGFloat = 14) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(DynoPalette.surface, in: shape).overlay(shape.strokeBorder(DynoPalette.hairline).allowsHitTesting(false))
    }
    func dynoFocusCue(radius: CGFloat = 6, outset: CGFloat = 3) -> some View { modifier(FocusCue(radius: radius, outset: outset)) }
    /// A text editor would keep Tab for itself and hold the keyboard. Option-Tab still types a tab.
    func tabLeavesEditor() -> some View {
        onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { press in
            guard !press.modifiers.contains(.option), let window = NSApp.currentEvent?.window, let editor = window.firstResponder as? NSView else { return .ignored }
            if press.modifiers.contains(.shift) { window.selectKeyView(preceding: editor) } else { window.selectKeyView(following: editor) }
            return .handled
        }
    }
}

/// SwiftUI tells the label of a button nothing about focus on the Mac, so the cue is drawn around the button.
private struct CuedButton<Look: ButtonStyle>: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let look: Look
    let radius, outset: CGFloat
    var body: some View { Button(configuration).buttonStyle(look).dynoFocusCue(radius: radius, outset: outset) }
}

struct DynoPrimaryButtonStyle: PrimitiveButtonStyle {
    var destructive = false
    func makeBody(configuration: Configuration) -> some View { CuedButton(configuration: configuration, look: Look(destructive: destructive), radius: 9, outset: 4) }
    private struct Look: ButtonStyle {
        @Environment(\.isEnabled) private var enabled
        @Environment(\.dynoAccent) private var accent
        let destructive: Bool
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.system(size: 13, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 13).frame(minHeight: 30)
                .foregroundStyle(!enabled ? DynoPalette.secondary : destructive ? .white : accent.foreground)
                .background(!enabled ? DynoPalette.elevated : destructive ? DynoPalette.destructive : accent.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 9))
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

/// Every other button with a visible body.
struct DynoButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { CuedButton(configuration: configuration, look: Look(), radius: 8, outset: 2) }
    private struct Look: ButtonStyle {
        @Environment(\.isEnabled) private var enabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.system(size: 13, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 11).frame(minHeight: 28)
                .foregroundStyle(enabled ? DynoPalette.ink : DynoPalette.secondary)
                .background(DynoPalette.ink.opacity(configuration.isPressed ? 0.16 : enabled ? 0.085 : 0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// A button that is only its label. The radius belongs to the focus cue.
struct DynoPlainButtonStyle: PrimitiveButtonStyle {
    var radius: CGFloat = 5
    var outset: CGFloat = 3
    func makeBody(configuration: Configuration) -> some View { CuedButton(configuration: configuration, look: Look(), radius: radius, outset: outset) }
    private struct Look: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
    }
}

/// A group of the island. Same surface, corner and label as the tiles of the dashboard.
struct DynoCard<Content: View>: View {
    var title: String?
    /// Takes the height of its neighbour in a row.
    var fills = false
    @ViewBuilder var content: Content
    init(_ title: String? = nil, fills: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.fills = fills
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { DashboardLabel(title: title).accessibilityAddTraits(.isHeader) }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .padding(14)
        .dynoSurface()
    }
}

struct IconButton: View {
    @Environment(\.dynoAccent) private var accent
    @Environment(\.isEnabled) private var enabled
    let symbol: String
    let label: String
    var prominent = false
    var action: () -> Void
    private var size: CGFloat { prominent ? 54 : 30 }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 19 : 12, weight: .semibold))
                .foregroundStyle(prominent ? accent.foreground : enabled ? DynoPalette.ink : DynoPalette.secondary)
                .frame(width: size, height: size)
                .background(prominent ? accent.color : DynoPalette.elevated, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(DynoPlainButtonStyle(radius: size / 2, outset: prominent ? 4 : 2))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A name on the left and its control at the right edge.
struct SettingRow<Control: View>: View {
    let title: String
    /// Most controls tell VoiceOver the name of their row themselves. A plain button does not.
    let titleIsRead: Bool
    @ViewBuilder var control: Control
    init(_ title: String, titleIsRead: Bool = false, @ViewBuilder control: () -> Control) { self.title = title; self.titleIsRead = titleIsRead; self.control = control() }
    var body: some View {
        HStack(spacing: 12) {
            Text(title).fixedSize(horizontal: false, vertical: true).accessibilityHidden(!titleIsRead)
            Spacer(minLength: 0)
            HStack(spacing: 10) { control }.labelsHidden()
        }.frame(minHeight: 22)
    }
}

struct SettingSwitch: View {
    let title: String
    @Binding var isOn: Bool
    init(_ title: String, isOn: Binding<Bool>) { self.title = title; _isOn = isOn }
    var body: some View { SettingRow(title) { Toggle(isOn: $isOn) { EmptyView() }.toggleStyle(DynoSwitchStyle()).accessibilityLabel(title) } }
}

/// The app's own text field frame with an accent focus cue, instead of the system focus ring.
struct FieldFrame: ViewModifier {
    @Environment(\.dynoAccent) private var accent
    let focused: Bool
    /// What an empty field asks for. The system draws its own prompt too pale to read while the field has focus.
    var prompt = ""
    func body(content: Content) -> some View {
        content.overlay(alignment: .leading) { Text(prompt).lineLimit(1).foregroundStyle(DynoPalette.secondary).allowsHitTesting(false).accessibilityHidden(true) }
            .textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 10).padding(.vertical, 7)
            .background(DynoPalette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(focused ? accent.color : DynoPalette.hairline, lineWidth: focused ? 1.5 : 1))
    }
}

struct DynoTextField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool
    init(_ prompt: String, text: Binding<String>) { self.prompt = prompt; _text = text }
    var body: some View {
        TextField(prompt, text: $text, prompt: Text(verbatim: "")).focused($focused).modifier(FieldFrame(focused: focused, prompt: text.isEmpty ? prompt : ""))
    }
}

struct EmptyFeature: View {
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(DynoPalette.secondary)
            Text(title).font(.system(size: 15, weight: .semibold, design: .rounded))
            Text(detail).font(.system(size: 13)).foregroundStyle(DynoPalette.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity).padding(.vertical, 22)
    }
}
