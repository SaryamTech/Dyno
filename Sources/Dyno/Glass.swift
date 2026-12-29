import AppKit
import DynoCore
import SwiftUI

/// The glass of the open island and of the launcher. `veil` is the share of Dyno's own canvas drawn over it.
struct DynoGlass: Equatable {
    /// How light the glass of macOS 26 gets over a white window in Dark, and how dark over a black one in Light.
    static let worst = (dark: 0.39, light: 0.67)
    /// With less, small text could not be read over every window.
    static let veils = 0.40...0.85
    /// The pictures of the design switch it off to show how it looks before macOS 26.
    static var usesLiquidGlass = true
    let veil: Double
    /// From the setting, 0 for the clearest to 1 for the most frosted.
    init(frosting: Double) { veil = Self.veils.lowerBound + min(1, max(0, frosting)) * (Self.veils.upperBound - Self.veils.lowerBound) }
    /// The ground text stands on in the worst case.
    func ground(_ scheme: ColorScheme) -> Double { scheme == .dark ? (1 - veil) * Self.worst.dark : veil * 0.98 + (1 - veil) * Self.worst.light }
}

private struct DynoGlassKey: EnvironmentKey { static let defaultValue: DynoGlass? = nil }
extension EnvironmentValues {
    /// Nothing where Dyno is solid.
    var dynoGlass: DynoGlass? {
        get { self[DynoGlassKey.self] }
        set { self[DynoGlassKey.self] = newValue }
    }
}

/// What Dyno's windows are made of: the solid canvas, or glass. It lies behind content that is already clipped, because glass inside a clipped or faded group cannot see what is behind the window.
struct DynoBackdrop<Outline: Shape>: View {
    let outline: Outline
    /// The height of a camera notch that the shape hangs from. The glass starts below it, so the notch has no visible edge.
    var notch: CGFloat = 0
    @Environment(\.dynoGlass) private var glass
    /// The pane shrinks with the closing island and goes once the canvas covers it. Taken away at once, it would stay behind in its full size and fade.
    @State private var lingers = false

    var body: some View {
        ZStack {
            if glass != nil || lingers { pane.transition(.identity) }
            outline.fill(DynoPalette.canvas).opacity(glass?.veil ?? 1)
            if notch > 0 {
                outline.fill(DynoPalette.canvas).mask(alignment: .top) {
                    LinearGradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: notch * 1.6)
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .onChange(of: glass != nil, initial: true) { _, isGlass in if isGlass { lingers = true } }
        .task(id: glass != nil) {
            guard glass == nil, lingers else { return }
            try? await Task.sleep(for: .seconds(IslandMotion.duration + 0.04))
            if !Task.isCancelled { lingers = false }
        }
    }
    @ViewBuilder private var pane: some View {
        if #available(macOS 26, *), DynoGlass.usesLiquidGlass { Color.clear.glassEffect(.regular, in: outline) } else { Frost().clipShape(outline) }
    }
}

/// Before macOS 26 there is no Liquid Glass. This is the frosted material of that time.
private struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Text and signs. On glass they stand out more, because the ground is lighter or darker than the canvas.
struct DynoInk: ShapeStyle, Hashable {
    let solid, glass: NSColor
    func resolve(in environment: EnvironmentValues) -> Color.Resolved { Color(nsColor: environment.dynoGlass == nil ? solid : glass).resolve(in: environment) }
}

struct GlassSettings: View {
    @EnvironmentObject private var store: DynoStore
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency

    var body: some View {
        SettingRow("Material") {
            DynoSegments(title: "Material", choices: [("Glass", true), ("Solid", false)], selection: $store.state.preferences.glass).frame(width: 160)
                .onChange(of: store.state.preferences.glass) { _, _ in store.changed() }
        }
        if store.state.preferences.glass {
            SettingRow("Frosting") {
                DynoSlider(title: "Frosting", value: $store.state.preferences.frosting, range: 0...1, step: 0.05, spoken: "\(Int((store.state.preferences.frosting * 100).rounded())) percent")
                    .frame(width: 190).onChange(of: store.state.preferences.frosting) { _, _ in store.changed() }
                Text("\(Int((store.state.preferences.frosting * 100).rounded()))%").foregroundStyle(DynoPalette.secondary).monospacedDigit().frame(width: 38, alignment: .trailing)
            }
        }
        Text(reducesTransparency ? "Dyno is solid because Reduce Transparency is on in macOS." : "For the open island and the launcher. The closed island is always solid.").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
    }
}
