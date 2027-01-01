import DynoCore
import SwiftUI
import UniformTypeIdentifiers

/// One curve for the shape, its content and the tabs. It does not overshoot, so the shape never leaves its window.
enum IslandMotion {
    static let duration = 0.32
    static let curve = Animation.smooth(duration: duration)
}

struct IslandView: View {
    @Environment(\.dynoAccent) private var theme
    @EnvironmentObject private var store: DynoStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.launcher) private var launcher
    @State private var dropTargeted = false
    @FocusState private var headerFocused: Bool
    private var reduceMotion: Bool { systemReduceMotion || store.state.preferences.reduceMotion }
    private var accent: Color { DynoPalette.ink }
    private var shoulder: CGFloat { store.metrics.notchWidth > 0 ? (store.expanded ? 14 : 8) : 0 }
    private var silhouette: IslandSilhouette { .init(shoulder: shoulder, radius: store.expanded ? 30 : 14) }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(width: store.metrics.frame.width)
            if store.expanded || store.preparing {
                VStack(spacing: 0) {
                    Group {
                        if store.needsOnboarding {
                            DynoScrollPage { onboarding }
                        } else if store.tab == .overview && !store.showingControls {
                            DynoScrollPage { GlanceView(monitor: store.monitor).padding(.horizontal, 20).padding(.top, 3) }
                        } else {
                            DynoScrollPage {
                                content.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 12)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                    .id(store.tab)
                                    .transition(.opacity.combined(with: .offset(y: 4)))
                            }
                        }
                    }
                    .focusSection() // Tab goes through all of the page, also the part below the edge, before the tab bar.
                    Spacer(minLength: 0)
                    if store.toast != nil || store.updateNotice != nil && !store.needsOnboarding { footer }
                    if !store.needsOnboarding { IslandTabBar { headerFocused = true } }
                }
                .padding(.horizontal, shoulder)
                // Laid out once in its final size. The moving shape only uncovers it.
                .frame(width: store.pageSize.width, height: store.pageSize.height)
                .transaction(value: store.metrics) { $0.animation = nil }
                .opacity(store.preparing ? 0 : 1).accessibilityHidden(store.preparing).allowsHitTesting(!store.preparing)
                .transition(store.preparing ? .identity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .frame(width: store.metrics.frame.width, height: store.metrics.frame.height, alignment: .top)
        .background { silhouette.fill(Color.white.opacity(0.005)) }
        .clipShape(silhouette)
        .background { DynoBackdrop(outline: silhouette, notch: store.metrics.notchWidth > 0 ? store.metrics.headerHeight : 0) }
        .contentShape(silhouette)
        .overlay {
            if dropTargeted {
                silhouette.fill(theme.color.opacity(0.14))
                    .overlay {
                        if !store.expanded {
                            HStack(spacing: 6) {
                                Image(systemName: "tray.and.arrow.down.fill")
                                Text("Drop to Shelf")
                            }
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(theme.color)
                        }
                    }
                    .allowsHitTesting(false)
            }
        }
        .tint(theme.color)
        .font(.system(size: 14))
        // Every control draws its own focus cue, which the edges of the island cannot cut off.
        .focusEffectDisabled()
        .animation(reduceMotion ? nil : IslandMotion.curve, value: store.expanded)
        .animation(reduceMotion ? nil : IslandMotion.curve, value: store.metrics)
        .animation(reduceMotion ? nil : IslandMotion.curve, value: store.tab)
        .onHover { hovering in
            if !store.expanded, store.hovering != hovering { store.hovering = hovering }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            store.tab = .shelf
            store.expanded = true
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in store.importFiles([url]) }
                }
            }
            return !providers.isEmpty
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: store.expanded) { _, expanded in
            // The closed island gives the keyboard back, so nothing in it may look focused.
            if !expanded { headerFocused = false }
        }
    }

    private var header: some View {
        GeometryReader { geometry in
            let metrics = IslandHeaderContentMetrics.make(size: geometry.size, restingHeight: store.metrics.headerHeight, notchWidth: store.metrics.notchWidth, expanded: store.expanded)
            headerContent(metrics)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(height: store.expanded ? store.metrics.headerHeight : nil)
        .frame(maxHeight: store.metrics.headerHeight + (store.expanded ? 0 : 6))
    }

    private func headerContent(_ metrics: IslandHeaderContentMetrics) -> some View {
        ZStack(alignment: .trailing) {
            Button {
                if let click = NSApp.currentEvent, click.type == .leftMouseUp { click.window?.makeFirstResponder(nil) }
                store.expanded.toggle()
            } label: {
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        if store.expanded {
                            Text(store.needsOnboarding ? "Dyno" : store.tab == .overview ? (store.showingControls ? "Controls" : "At a glance") : store.tab.title)
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(DynoPalette.secondary)
                        } else if !dropTargeted {
                            CollapsedHeaderLeading(metrics: metrics, accent: accent)
                        }
                    }.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(width: store.metrics.notchWidth)
                    Group {
                        if store.expanded {
                            Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold)).foregroundStyle(DynoPalette.secondary)
                                .frame(width: 30, height: 20)
                                .overlay { if headerFocused, store.expanded { headerFocusCue } }
                                .padding(.trailing, -10)
                        } else if !dropTargeted {
                            CollapsedHeaderTrailing(metrics: metrics, accent: accent)
                        }
                    }.frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.horizontal, metrics.horizontalInset)
                .frame(height: metrics.height)
                .contentShape(Rectangle())
            }
            // Its focus cue sits inside the island. A ring around this full-width button would be cut off at the window edges.
            .buttonStyle(.plain)
            .focused($headerFocused)
            .accessibilityLabel(store.expanded ? "Collapse Dyno" : "Expand Dyno")
            if !store.expanded && !dropTargeted {
                CollapsedHeaderPlaybackButton(metrics: metrics)
            }
        }
        .frame(height: metrics.height)
    }
    private var headerFocusCue: some View {
        Capsule().strokeBorder(theme.color, lineWidth: 2).allowsHitTesting(false).accessibilityHidden(true)
    }
    @ViewBuilder private var content: some View {
        switch store.tab {
        case .overview: ControlsView()
        case .focus: FocusWorkspaceView()
        case .shelf: ShelfView()
        case .notes: NotesView()
        case .settings: PreferencesView()
        }
    }
    private var footer: some View {
        HStack(spacing: 6) {
            if let toast = store.toast {
                Image(systemName: "info.circle.fill").foregroundStyle(accent)
                Text(toast).lineLimit(2).textSelection(.enabled)
                Spacer(minLength: 0)
                Button { store.toast = nil } label: { Image(systemName: "xmark") }.buttonStyle(DynoPlainButtonStyle())
            } else if let version = store.updateNotice {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(accent)
                Text("Dyno \(version) is available.")
                Button("See what’s new") { store.openUpdatePage() }.buttonStyle(DynoLinkStyle())
                Spacer(minLength: 0)
                Button { store.dismissUpdate() } label: { Image(systemName: "xmark") }.buttonStyle(DynoPlainButtonStyle()).accessibilityLabel("Hide this notice")
            }
        }
        .font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(DynoPalette.secondary)
        .padding(.horizontal, 22).padding(.vertical, 6)
    }
    private var onboarding: some View { SetupPrompt() }
}

struct IslandTabBar: View {
    /// Tab on the last button starts again at the top.
    let wrap: () -> Void
    @EnvironmentObject private var store: DynoStore
    @Environment(\.dynoAccent) private var theme
    @Namespace private var navigationAnimation

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(store.visibleTabs.enumerated()), id: \.element.id) { index, tab in
                Button {
                    // The focus may be on another tab or on something that goes with the old page. After a click, Tab starts again at the top.
                    if let click = NSApp.currentEvent, click.type == .leftMouseUp { click.window?.makeFirstResponder(nil) }
                    if tab == .overview { store.showingControls = false }
                    store.tab = tab
                } label: {
                    Text(Image(systemName: tab.symbol)).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(store.tab == tab ? theme.color : DynoPalette.secondary)
                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: 32)
                    .background {
                        if store.tab == tab {
                            Capsule().fill(theme.color.opacity(0.12))
                                .matchedGeometryEffect(id: "activeTab", in: navigationAnimation)
                        }
                    }
                    .padding(.horizontal, 1).padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(DynoPlainButtonStyle(radius: 16, outset: 0))
                .onKeyPress(keys: [.tab]) { press in
                    guard tab == store.visibleTabs.last, press.modifiers.isEmpty else { return .ignored }
                    wrap()
                    return .handled
                }
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(store.tab == tab ? [.isSelected] : [])
                .help("\(tab.title) (⌘\(index + 1))")
            }
        }
        .padding(.horizontal, 20).padding(.top, 5).padding(.bottom, 11)
        .background(Color.white.opacity(0.005))
        .focusSection()
    }
}

/// Only instantiated while the island is closed, so 1 Hz playback progress updates never re-evaluate the expanded island.
private struct CollapsedHeaderLeading: View {
    @EnvironmentObject private var store: DynoStore
    @EnvironmentObject private var media: MediaService
    let metrics: IslandHeaderContentMetrics
    let accent: Color
    var body: some View {
        if store.nextTimer == nil, !store.state.focus.clock.isRunning, !store.eyeBreak.isWarning, media.track == nil {
            DynoLogoView(animated: store.hovering)
                .frame(width: metrics.symbolSize * 1.15, height: metrics.symbolSize * 1.15)
                .frame(width: metrics.symbolSize, height: metrics.symbolSize)
        } else {
            let symbol = store.nextTimer != nil ? "timer"
                : store.state.focus.clock.isRunning ? "circle.dotted"
                : store.eyeBreak.isWarning ? "eye"
                : "music.note"
            Image(systemName: symbol)
                .font(.system(size: 13 * metrics.scale, weight: .medium)).foregroundStyle(accent.opacity(0.8))
                .frame(width: metrics.symbolSize, height: metrics.symbolSize)
        }
    }
}

private struct CollapsedHeaderTrailing: View {
    @EnvironmentObject private var store: DynoStore
    @EnvironmentObject private var media: MediaService
    let metrics: IslandHeaderContentMetrics
    let accent: Color
    var body: some View {
        if let timer = store.nextTimer {
            HStack(spacing: 4 * metrics.scale) {
                Image(systemName: "timer").font(.system(size: 12 * metrics.scale))
                Text(clockText(timer.remaining(at: store.now))).font(.system(size: 13 * metrics.scale, weight: .medium, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.85)
            }.foregroundStyle(accent).frame(height: metrics.symbolSize)
        } else if store.state.focus.clock.isRunning {
            Text(clockText(store.state.focus.clock.remaining(at: store.now)))
                .font(.system(size: 13 * metrics.scale, weight: .medium, design: .monospaced)).foregroundStyle(accent)
                .lineLimit(1).minimumScaleFactor(0.85)
        } else if store.eyeBreak.isWarning {
            Text(clockText(store.eyeBreak.remainingSeconds))
                .font(.system(size: 13 * metrics.scale, weight: .medium, design: .monospaced)).foregroundStyle(accent)
                .lineLimit(1).minimumScaleFactor(0.85)
        } else if media.track != nil {
            Color.clear.frame(width: metrics.playbackWidth, height: metrics.height).accessibilityHidden(true)
        } else {
            Color.clear.frame(height: 1).accessibilityHidden(true)
        }
    }
}

private struct CollapsedHeaderPlaybackButton: View {
    @Environment(\.dynoAccent) private var theme
    @EnvironmentObject private var store: DynoStore
    @EnvironmentObject private var media: MediaService
    let metrics: IslandHeaderContentMetrics
    var body: some View {
        if store.nextTimer == nil, !store.state.focus.clock.isRunning, !store.eyeBreak.isWarning, let track = media.track {
            Button { Task { await media.command("toggle") } } label: {
                Image(systemName: track.playbackActionSymbol)
                    .font(.system(size: 13 * metrics.scale, weight: .semibold))
                    .foregroundStyle(theme.color)
                    .frame(width: metrics.playbackWidth, height: metrics.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(DynoPlainButtonStyle())
            .disabled(!media.connected || media.busy)
            .help(track.playbackActionLabel)
            .accessibilityLabel(track.playbackActionLabel)
            .accessibilityValue(track.playbackStateLabel)
            .padding(.trailing, metrics.playbackTrailingInset)
        }
    }
}
