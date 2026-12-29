import AppKit
import DynoCore
import SwiftUI

/// Contrast as WCAG counts it, for the colours the app really uses.
@objcMembers final class PaletteTests: DynoTestCase {
    private func opaque(_ color: NSColor, in name: NSAppearance.Name, over background: AccentColor? = nil) -> AccentColor {
        var result = AccentColor.black
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            guard let color = color.usingColorSpace(.sRGB) else { return }
            func mix(_ value: CGFloat, _ below: Double) -> Double { Double(value * color.alphaComponent) + below * Double(1 - color.alphaComponent) }
            result = AccentColor(red: mix(color.redComponent, background?.red ?? 0), green: mix(color.greenComponent, background?.green ?? 0), blue: mix(color.blueComponent, background?.blue ?? 0))
        }
        return result
    }
    func testTextIsReadableOnEverySurface() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let canvas = opaque(NSColor(DynoPalette.canvas), in: name)
            let accent = DynoAccentTheme(selection: .hotRed, scheme: name == .aqua ? .light : .dark).color
            var surfaces = [canvas]
            for layer in [DynoPalette.surface, DynoPalette.elevated, accent.opacity(0.12)] { surfaces.append(opaque(NSColor(layer), in: name, over: canvas)) }
            for surface in surfaces {
                for (label, ink) in [("secondary", DynoPalette.secondaryInk), ("warning", DynoPalette.warningInk), ("critical", DynoPalette.criticalInk)] {
                    let contrast = opaque(ink.solid, in: name).contrast(with: surface)
                    XCTAssertTrue(contrast >= 4.5, "\(label) in \(name.rawValue) on \(surface.hexString): \(contrast)")
                }
            }
            XCTAssertTrue(opaque(NSColor(DynoPalette.destructive), in: name).contrast(with: .white) >= 4.5)
        }
    }
    /// Over the worst window there is, a white one in Dark and a black one in Light, at both ends of the frosting.
    func testTextIsReadableOnGlass() {
        for (name, scheme) in [(NSAppearance.Name.aqua, ColorScheme.light), (.darkAqua, .dark)] {
            for frosting in [-1, 0, 0.35, 1, 2.0] {
                let glass = DynoGlass(frosting: frosting), ground = glass.ground(scheme), pane = AccentColor(red: ground, green: ground, blue: ground)
                XCTAssertTrue(DynoGlass.veils.contains(glass.veil))
                for layer in [Color.clear, DynoPalette.surface] {
                    let surface = opaque(NSColor(layer), in: name, over: pane)
                    for (label, ink) in [("secondary", DynoPalette.secondaryInk), ("warning", DynoPalette.warningInk), ("critical", DynoPalette.criticalInk)] {
                        let contrast = opaque(ink.glass, in: name).contrast(with: surface)
                        XCTAssertTrue(contrast >= 4.5, "\(label) in \(name.rawValue) on \(surface.hexString): \(contrast)")
                    }
                }
                XCTAssertTrue(opaque(NSColor(DynoAccentTheme(selection: .hotRed, scheme: scheme, glass: glass).color), in: name).contrast(with: pane) >= 4.49)
            }
        }
    }
}
