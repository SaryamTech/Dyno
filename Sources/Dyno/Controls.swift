import AppKit
import DynoCore
import SwiftUI

/// The controls that macOS draws in its own way otherwise. Each is one stop for Tab, answers the arrow keys and tells VoiceOver its name and value.

/// One of a few choices, all visible.
struct DynoSegments<Value: Hashable>: View {
    @Environment(\.dynoAccent) private var accent
    let title: String
    let choices: [(title: String, value: Value)]
    @Binding var selection: Value
    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { choice in
                let selected = choice.value == selection
                Button { selection = choice.value } label: {
                    Text(choice.title).font(.system(size: 12.5, weight: selected ? .semibold : .regular)).lineLimit(1)
                        .foregroundStyle(selected ? accent.color : DynoPalette.ink)
                        .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 24)
                        .background(selected ? accent.color.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).focusable(false).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2).background(DynoPalette.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .focusable(true, interactions: .activate).dynoFocusCue(radius: 9, outset: 2)
        .onKeyPress(.leftArrow) { move(-1) }.onKeyPress(.rightArrow) { move(1) }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
    private func move(_ step: Int) -> KeyPress.Result {
        guard let index = choices.firstIndex(where: { $0.value == selection }), choices.indices.contains(index + step) else { return .handled }
        selection = choices[index + step].value
        return .handled
    }
}

/// One of many choices in a menu that opens below the button.
struct DynoChoice<Value: Hashable>: View {
    let title: String
    let choices: [(title: String, value: Value)]
    @Binding var selection: Value
    @State private var place = MenuPlace()
    private var current: String { choices.first { $0.value == selection }?.title ?? "None" }
    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Text(current)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(DynoPalette.secondary)
            }
        }
        .buttonStyle(DynoButtonStyle()).background(place)
        .onKeyPress(keys: [.upArrow, .downArrow]) { _ in open(); return .handled }
        .accessibilityLabel(title).accessibilityValue(current).accessibilityHint("Opens a list of choices.")
        .accessibilityAdjustableAction { direction in
            guard let index = choices.firstIndex(where: { $0.value == selection }) else { return }
            let next = direction == .increment ? index + 1 : index - 1
            if choices.indices.contains(next) { selection = choices[next].value }
        }
    }
    private func open() { place.open(choices.map { ($0.title, $0.value == selection) }) { selection = choices[$0].value } }
}

/// Knows where its button is, for the menu that belongs to it.
private struct MenuPlace: NSViewRepresentable {
    private let view = Anchor()
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ view: NSView, context: Context) {}
    func open(_ titles: [(title: String, chosen: Bool)], choose: @escaping (Int) -> Void) {
        guard view.window != nil else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.font = .systemFont(ofSize: 13)
        menu.minimumWidth = view.bounds.width
        view.chosen = choose
        for (index, item) in titles.enumerated() {
            let row = NSMenuItem(title: item.title, action: #selector(Anchor.choose), keyEquivalent: "")
            row.target = view
            row.tag = index
            row.state = item.chosen ? .on : .off
            menu.addItem(row)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 5 : -5), in: view)
    }
    final class Anchor: NSView {
        var chosen: (Int) -> Void = { _ in }
        @objc func choose(_ item: NSMenuItem) { chosen(item.tag) }
    }
}

struct DynoSlider: View {
    @Environment(\.dynoAccent) private var accent
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// What VoiceOver says for the current value.
    let spoken: String
    private let knob: CGFloat = 14
    private var share: CGFloat { CGFloat((min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)) }
    var body: some View {
        GeometryReader { geometry in
            let travel = max(1, geometry.size.width - knob)
            ZStack(alignment: .leading) {
                Capsule().fill(DynoPalette.ink.opacity(0.16)).frame(height: 4)
                Capsule().fill(accent.color).frame(width: knob / 2 + travel * share, height: 4)
                Circle().fill(.white).overlay(Circle().strokeBorder(.black.opacity(0.14), lineWidth: 0.5)).shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                    .frame(width: knob, height: knob).offset(x: travel * share)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(range.lowerBound + Double(($0.location.x - knob / 2) / travel) * (range.upperBound - range.lowerBound)) })
        }
        .frame(height: 20)
        .focusable(true, interactions: .activate).dynoFocusCue(radius: 8, outset: 2)
        .onKeyPress(keys: [.leftArrow, .downArrow]) { _ in set(value - step); return .handled }
        .onKeyPress(keys: [.rightArrow, .upArrow]) { _ in set(value + step); return .handled }
        .accessibilityElement().accessibilityLabel(title).accessibilityValue(spoken)
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? step : -step)) }
    }
    private func set(_ wanted: Double) {
        let new = min(max((wanted / step).rounded() * step, range.lowerBound), range.upperBound)
        if new != value { value = new }
    }
}

/// A number that goes up and down, with its text between the two buttons.
struct DynoStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    let text: String
    var body: some View {
        HStack(spacing: 0) {
            button("minus", -step)
            Text(text).font(.system(size: 13)).monospacedDigit().lineLimit(1).padding(.horizontal, 4).frame(minWidth: 74)
            button("plus", step)
        }
        .background(DynoPalette.ink.opacity(0.085), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .focusable(true, interactions: .activate).dynoFocusCue(radius: 8, outset: 2)
        .onKeyPress(keys: [.leftArrow, .downArrow]) { _ in change(-step); return .handled }
        .onKeyPress(keys: [.rightArrow, .upArrow]) { _ in change(step); return .handled }
        .accessibilityElement().accessibilityLabel(title).accessibilityValue(text)
        .accessibilityAdjustableAction { change($0 == .increment ? step : -step) }
    }
    private func button(_ symbol: String, _ step: Int) -> some View {
        let possible = range.contains(value + step)
        return Button { change(step) } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(DynoPalette.ink.opacity(possible ? 0.85 : 0.3)).frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).focusable(false).disabled(!possible).buttonRepeatBehavior(.enabled)
    }
    private func change(_ step: Int) { if range.contains(value + step) { value += step } }
}

/// On or off. The switch of macOS turns grey whenever its window is not the key window, and then on looks like off.
struct DynoSwitchStyle: ToggleStyle {
    static let size = CGSize(width: 34, height: 20)
    func makeBody(configuration: Configuration) -> some View { Switch(configuration: configuration) }
    private struct Switch: View {
        @Environment(\.dynoAccent) private var accent
        @Environment(\.dynoReducesMotion) private var reduceMotion
        let configuration: ToggleStyleConfiguration
        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: 10) {
                    Capsule().fill(configuration.isOn ? accent.color : DynoPalette.ink.opacity(0.2)).frame(width: size.width, height: size.height)
                        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                            Circle().fill(configuration.isOn ? accent.foreground : .white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5).padding(2)
                        }
                        .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: configuration.isOn)
                    configuration.label
                }.contentShape(Rectangle())
            }
            .buttonStyle(DynoPlainButtonStyle(radius: 10, outset: 4)).accessibilityAddTraits(.isToggle).accessibilityValue(configuration.isOn ? "On" : "Off")
        }
    }
}

/// A box with a tick, for things to do and to agree to.
struct DynoCheckStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Box(configuration: configuration) }
    private struct Box: View {
        @Environment(\.dynoAccent) private var accent
        let configuration: ToggleStyleConfiguration
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
            Button { configuration.isOn.toggle() } label: {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy)).foregroundStyle(accent.foreground).opacity(configuration.isOn ? 1 : 0)
                        .frame(width: 17, height: 17).background(configuration.isOn ? accent.color : .clear, in: shape)
                        .overlay(shape.strokeBorder(configuration.isOn ? .clear : DynoPalette.secondary, lineWidth: 1.25))
                    configuration.label
                }.contentShape(Rectangle())
            }
            .buttonStyle(DynoPlainButtonStyle()).accessibilityAddTraits(.isToggle).accessibilityValue(configuration.isOn ? "On" : "Off")
        }
    }
}

/// Opens the colour panel of macOS and follows it.
struct DynoColorButton: View {
    let title: String
    @Binding var color: AccentColor
    @State private var panel = PanelLink()
    var body: some View {
        Button { panel.open(color.swiftUIColor) { color = $0 } } label: {
            HStack(spacing: 7) {
                Circle().fill(color.swiftUIColor).overlay(Circle().strokeBorder(DynoPalette.ink.opacity(0.2), lineWidth: 0.5)).frame(width: 14, height: 14)
                Text("Custom…")
            }
        }
        .buttonStyle(DynoButtonStyle()).accessibilityLabel(title).accessibilityValue(color.hexString).accessibilityHint("Opens the colour panel.")
        .onDisappear { panel.close() }
    }
    @MainActor private final class PanelLink: NSObject {
        private var change: (AccentColor) -> Void = { _ in }
        private var isOpen = false
        func open(_ color: Color, change: @escaping (AccentColor) -> Void) {
            self.change = change
            isOpen = true
            let panel = NSColorPanel.shared
            panel.setTarget(nil)
            panel.showsAlpha = false
            // Dyno is never the active app, and its windows float.
            panel.hidesOnDeactivate = false
            panel.level = .popUpMenu
            panel.color = NSColor(color)
            panel.setTarget(self)
            panel.setAction(#selector(picked))
            panel.orderFront(nil)
        }
        func close() {
            guard isOpen else { return }
            isOpen = false
            NSColorPanel.shared.setTarget(nil)
            NSColorPanel.shared.orderOut(nil)
        }
        @objc private func picked(_ panel: NSColorPanel) {
            guard let color = panel.color.usingColorSpace(.sRGB) else { return }
            change(AccentColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent))
        }
    }
}

/// Text that opens something: a page, a document or another app.
struct DynoLinkStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration) }
    private struct Styled: View {
        @Environment(\.dynoAccent) private var accent
        let configuration: PrimitiveButtonStyleConfiguration
        var body: some View { Button(configuration).buttonStyle(DynoPlainButtonStyle()).foregroundStyle(accent.color).underline(pattern: .solid, color: accent.color.opacity(0.5)) }
    }
}

/// A page that scrolls. Where it goes on past an edge, it fades out there.
struct DynoScrollPage<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var hidden = Hidden()
    private struct Hidden: Equatable { var above = false, below = false }
    var body: some View {
        GeometryReader { page in
            ScrollView {
                content.background {
                    GeometryReader { inner in
                        let frame = inner.frame(in: .named("page"))
                        // The blank part at the end of a page is nothing to announce.
                        Color.clear.onChange(of: Hidden(above: frame.minY < -4, below: frame.maxY - 13 > page.size.height), initial: true) { _, new in hidden = new }
                    }
                }
            }
            .coordinateSpace(.named("page")).scrollIndicators(.hidden)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(hidden.above ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 18)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(hidden.below ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 18)
                }
            }
        }
    }
}

/// A window whose controls all draw Dyno’s focus cue. The text fields of macOS would add the system ring to it.
class CuedPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        (responder as? NSView)?.focusRingType = .none
        return super.makeFirstResponder(responder)
    }
}
