import DynoCore
import SwiftUI

/// The island's first page: what is playing, what is next, and how the Mac is doing.
struct GlanceView: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore
    @EnvironmentObject private var calendar: CalendarService
    /// Not observed here: only the meters follow it.
    let monitor: SystemMonitor

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                IslandPlayerView(compact: true).frame(maxWidth: .infinity)
                Rectangle().fill(DynoPalette.hairline).frame(width: 1, height: 116).padding(.top, 4)
                agenda.frame(maxWidth: .infinity, alignment: .topLeading)
            }.frame(height: 126, alignment: .top)
            DashboardMeters(monitor: monitor)
            HStack(spacing: 10) {
                clockTile
                weatherTile
                Button { store.showingControls = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 13))
                        .frame(width: 46).frame(maxHeight: .infinity).dynoSurface().contentShape(Rectangle())
                }.buttonStyle(DynoPlainButtonStyle(radius: 14, outset: 0))
                    .help("All controls, calendar, reminders and launchers").accessibilityLabel("Open all controls")
            }.frame(height: 46)
        }
    }

    private var agenda: some View {
        let events = calendar.events(at: store.now)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(store.now, format: .dateTime.day()).font(.system(size: 32, weight: .light, design: .rounded)).foregroundStyle(accent.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.now, format: .dateTime.weekday(.wide)).font(.system(size: 12, weight: .medium))
                    Text(store.now, format: .dateTime.month(.wide)).font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
                }
            }.frame(height: 34).accessibilityElement(children: .combine)
            if events.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(calendar.eventsAllowed ? "Nothing in the next 24 hours" : "See your next meeting here")
                        .font(.system(size: 12, weight: .medium))
                    Button { store.showingControls = true } label: {
                        Text(calendar.eventsAllowed ? "Open calendar & reminders" : "Connect Calendar…").font(.system(size: 11)).foregroundStyle(accent.color)
                            .contentShape(Rectangle())
                    }.buttonStyle(DynoPlainButtonStyle())
                }
            }
            ForEach(events.prefix(2)) { event in
                HStack(spacing: 8) {
                    Capsule().fill(accent.color.opacity(event.start <= store.now ? 1 : 0.45)).frame(width: 3, height: 28).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Text(event.timing(at: store.now)).font(.system(size: 11)).monospacedDigit().foregroundStyle(DynoPalette.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let url = event.meetingURL {
                        Link("Join", destination: url).buttonStyle(DynoPlainButtonStyle()).foregroundStyle(accent.color).font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9).padding(.vertical, 4).background(accent.color.opacity(0.12), in: Capsule())
                            .accessibilityLabel("Join \(event.title)")
                    }
                }
            }
        }
    }

    /// The nearest running clock: a timer, then a focus session, or an invitation to start one.
    private var clockTile: some View {
        let focus = store.state.focus.clock
        let timer = store.nextTimer.flatMap { timer in !focus.isRunning || timer.remaining(at: store.now) <= focus.remaining(at: store.now) ? timer : nil }
        let clock = timer ?? (focus.isRunning ? focus : nil)
        return Button { store.tab = timer != nil ? .timers : .focus } label: {
            DashboardStrip(symbol: timer != nil ? "timer" : "circle.dotted", title: clock.map { clockText($0.remaining(at: store.now)) } ?? "Start focus",
                           detail: timer?.name ?? (focus.isRunning ? store.state.focus.phase.title : "\(store.state.focus.configuration.workMinutes) min"))
        }.buttonStyle(DynoPlainButtonStyle(radius: 14, outset: 0)).help(timer != nil ? "Open timers" : "Open focus")
    }

    private var weatherTile: some View {
        Button { store.tab = .weather } label: {
            if let location = store.selectedLocation, let cache = store.currentWeather {
                DashboardStrip(symbol: cache.forecast.condition.symbol(isDay: cache.forecast.current.is_day == 1),
                               title: store.temperature(cache.forecast.current.temperature_2m), detail: location.name, isNeutral: true)
            } else {
                DashboardStrip(symbol: "cloud.sun", title: "Weather", detail: store.selectedLocation == nil ? "Add a place" : "Not loaded yet", isNeutral: true)
            }
        }.buttonStyle(DynoPlainButtonStyle(radius: 14, outset: 0)).help("Open weather")
    }
}

struct IslandPlayerView: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var media: MediaService
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            HStack(spacing: compact ? 9 : 12) {
                RoundedRectangle(cornerRadius: compact ? 8 : 12, style: .continuous)
                    .fill(accent.color.opacity(0.10))
                    .overlay {
                        Image(systemName: "play.rectangle.fill").font(.system(size: compact ? 17 : 25)).foregroundStyle(accent.color)
                    }.frame(width: compact ? 36 : 52, height: compact ? 36 : 52)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(media.track?.title ?? "Nothing playing")
                        .font(.system(size: compact ? 14 : 17, weight: .semibold)).lineLimit(compact ? 1 : 2)
                    Text(media.track?.author ?? (media.browser == .system ? "System Now Playing" : "YouTube"))
                        .font(.system(size: compact ? 12 : 13)).foregroundStyle(DynoPalette.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let track = media.track {
                if let duration = track.duration, duration > 0 {
                    if compact {
                        GeometryReader { geometry in
                            Capsule().fill(DynoPalette.elevated)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(accent.color)
                                        .frame(width: geometry.size.width * min(1, max(0, track.position / duration)))
                                }
                        }.frame(height: 2).accessibilityLabel("Playback \(clockText(track.position)) of \(clockText(duration))")
                    } else {
                        PlaybackScrubber(position: track.position, duration: duration) { value in
                            Task { await media.command("seek", position: value) }
                        }
                            .disabled(media.busy).accessibilityLabel("Playback position")
                        HStack {
                            Text(clockText(track.position))
                            Spacer()
                            Text(clockText(duration))
                        }.font(.system(size: 11, design: .monospaced)).foregroundStyle(DynoPalette.secondary)
                    }
                } else {
                    Text("LIVE").font(.system(size: 10, weight: .semibold)).foregroundStyle(DynoPalette.secondary)
                }
                HStack(spacing: compact ? 16 : 30) {
                    playbackButton("backward.fill", "Rewind 10 seconds", action: "back")
                    playbackButton(track.playbackActionSymbol, track.playbackActionLabel, action: "toggle", primary: true)
                    playbackButton("forward.fill", "Next track", action: "next")
                }.frame(maxWidth: .infinity).disabled(media.busy)
            } else {
                Text("Bring your soundtrack along.").font(.system(size: compact ? 12 : 13)).foregroundStyle(DynoPalette.secondary)
                if compact {
                    MediaOpenButton()
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func playbackButton(_ symbol: String, _ label: String, action: String, primary: Bool = false) -> some View {
        Button { Task { await media.command(action) } } label: {
            Image(systemName: symbol).font(.system(size: primary ? (compact ? 18 : 23) : (compact ? 12 : 16), weight: .semibold))
                .foregroundStyle(primary ? accent.color : DynoPalette.ink)
                .frame(width: compact ? 28 : 40, height: compact ? 28 : 36).contentShape(Rectangle())
        }.buttonStyle(DynoPlainButtonStyle()).help(label).accessibilityLabel(label)
    }
}

private struct PlaybackScrubber: View {
    @Environment(\.dynoAccent) private var accent
    @Environment(\.isEnabled) private var enabled
    @GestureState private var draggingFraction: CGFloat?
    let position: Double
    let duration: Double
    let seek: (Double) -> Void

    private var fraction: CGFloat { draggingFraction ?? min(1, max(0, position / max(1, duration))) }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(DynoPalette.elevated).frame(height: 2)
                Capsule().fill(accent.color).frame(width: geometry.size.width * fraction, height: 2)
                Circle().fill(accent.color).frame(width: 6, height: 6)
                    .offset(x: max(0, geometry.size.width - 6) * fraction)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($draggingFraction) { value, state, _ in
                    guard enabled else { return }
                    state = min(1, max(0, value.location.x / max(1, geometry.size.width)))
                }
                .onEnded { value in
                    guard enabled else { return }
                    seek(Double(min(1, max(0, value.location.x / max(1, geometry.size.width)))) * duration)
                })
        }.frame(height: 14)
            .accessibilityElement().accessibilityLabel("Playback position")
            .accessibilityValue("\(clockText(position)) of \(clockText(duration))")
            .accessibilityAdjustableAction { direction in
                guard enabled else { return }
                switch direction {
                case .increment: seek(min(duration, position + 10))
                case .decrement: seek(max(0, position - 10))
                @unknown default: break
                }
            }
    }
}

private struct MediaOpenButton: View {
    @EnvironmentObject private var store: DynoStore
    var body: some View {
        Button { store.tab = .media } label: {
            Label("Open player", systemImage: "arrow.up.right").font(.system(size: 12, weight: .medium))
                .padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(DynoPlainButtonStyle())
    }
}
