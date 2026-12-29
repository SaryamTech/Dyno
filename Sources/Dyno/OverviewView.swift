import AppKit
import SwiftUI
import DynoCore

struct ControlsView: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore
    @EnvironmentObject private var system: SystemService
    @EnvironmentObject private var calendar: CalendarService
    @State private var shortcutName = ""
    @State private var launcherTitle = ""
    @State private var launcherURL = ""
    @State private var addingLauncher = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { store.showingControls = false } label: { Label("Dashboard", systemImage: "chevron.left") }
                    .buttonStyle(DynoPlainButtonStyle()).font(.system(size: 13)).foregroundStyle(DynoPalette.secondary)
                Spacer()
                Text(store.now, format: .dateTime.hour().minute()).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(DynoPalette.secondary)
            }
            HStack(alignment: .top, spacing: 12) {
                DynoCard("Your Mac", fills: true) {
                    HStack {
                        Image(systemName: system.battery == nil ? "powerplug.fill" : system.charging ? "battery.100percent.bolt" : "battery.75percent").foregroundStyle(DynoPalette.secondary).font(.system(size: 19))
                        Text(system.battery.map { "\($0)%" } ?? "AC power").font(.system(size: 23, weight: .light, design: .rounded))
                    }
                    Text(system.battery == nil ? "Desktop power" : system.charging ? "Connected to power" : "On battery").font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                    VolumeControl()
                    Button {
                        system.toggleMicrophone()
                        store.showToast(system.error ?? (system.microphoneMuted ? "Input device muted" : "Input device unmuted"))
                    } label: {
                        Label(system.microphoneMuted ? "Unmute microphone" : "Mute microphone", systemImage: system.microphoneMuted ? "mic.slash.fill" : "mic.fill")
                    }.buttonStyle(DynoButtonStyle()).disabled(!system.hasMicrophoneControl)
                    if !system.hasMicrophoneControl { Text("Input mute is unavailable on this audio device.").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary) }
                    if let error = system.error { Text(error).font(.system(size: 12)).foregroundStyle(DynoPalette.ink) }
                }
                DynoCard("A moment for you", fills: true) {
                    Text(store.state.focus.phase.title).foregroundStyle(DynoPalette.secondary)
                    Text(clockText(store.state.focus.clock.remaining(at: store.now))).font(.system(size: 32, weight: .light, design: .rounded)).monospacedDigit()
                    HStack {
                        Button(store.state.focus.clock.isRunning ? "Pause focus" : "Start focus") { store.focusAction("toggle") }.buttonStyle(DynoPrimaryButtonStyle())
                        Button("Open") { store.tab = .focus }.buttonStyle(DynoButtonStyle())
                    }
                    if let location = store.selectedLocation, let cache = store.currentWeather {
                        Button { store.tab = .weather } label: {
                            Label("\(location.name) · \(store.temperature(cache.forecast.current.temperature_2m))", systemImage: cache.forecast.condition.symbol(isDay: cache.forecast.current.is_day == 1))
                        }.buttonStyle(DynoPlainButtonStyle()).padding(.top, 4)
                    }
                }
            }.fixedSize(horizontal: false, vertical: true)
            calendarCard
            DynoCard("Connected devices") {
                if !store.state.preferences.bluetooth {
                    Button("Show connected Bluetooth devices") {
                        store.state.preferences.bluetooth = true
                        store.changed()
                        system.refreshAsync(includeBluetooth: true)
                    }.buttonStyle(DynoButtonStyle())
                } else if system.devices.isEmpty {
                    Text("No connected Bluetooth devices reported.").foregroundStyle(DynoPalette.secondary)
                } else {
                    ForEach(system.devices, id: \.self) { name in Label(name, systemImage: "wave.3.right") }
                }
                Text("Device batteries and AirPods switching are not exposed by this integration.").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
            }
            launchers
        }
        .onAppear {
            if store.state.preferences.bluetooth { system.refreshAsync(includeBluetooth: true) }
        }
    }
    private var calendarCard: some View {
        DynoCard("On the horizon") {
            if calendar.eventsAllowed {
                let events = calendar.events(at: store.now)
                if events.isEmpty { Text("No upcoming meetings in the next 24 hours.").foregroundStyle(DynoPalette.secondary) }
                ForEach(events) { event in
                    HStack {
                        RoundedRectangle(cornerRadius: 2).fill(accent.color).frame(width: 3, height: 29)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.title).fontWeight(.medium).lineLimit(1)
                            Text(event.timing(at: store.now)).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary)
                        }
                        Spacer()
                        if let url = event.meetingURL { Link("Join", destination: url).buttonStyle(DynoButtonStyle()) }
                    }
                }
            } else {
                HStack {
                    Label("Your next meeting, at a glance.", systemImage: "calendar").foregroundStyle(DynoPalette.secondary)
                    Spacer()
                    Button("Connect Calendar") { Task { await calendar.requestEvents() } }.buttonStyle(DynoButtonStyle())
                }
            }
            Divider().overlay(DynoPalette.hairline).allowsHitTesting(false)
            if calendar.remindersAllowed {
                if calendar.reminders.isEmpty { Text("No reminders due in the next 24 hours.").foregroundStyle(DynoPalette.secondary) }
                ForEach(calendar.reminders) { reminder in
                    Button { calendar.completeReminder(reminder) } label: {
                        Label(reminder.title, systemImage: "circle").frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(DynoPlainButtonStyle())
                }
            } else {
                HStack {
                    Label("Bring your reminders here.", systemImage: "checklist").foregroundStyle(DynoPalette.secondary)
                    Spacer()
                    Button("Connect Reminders") { Task { await calendar.requestReminders() } }.buttonStyle(DynoButtonStyle())
                }
            }
            if let error = calendar.error { Text(error).foregroundStyle(DynoPalette.ink).font(.system(size: 12)) }
        }
    }
    private var launchers: some View {
        DynoCard("Little shortcuts") {
            HStack {
                ForEach(store.state.launchers) { launcher in
                    Button {
                        if let url = URL(string: launcher.url) { NSWorkspace.shared.open(url) }
                    } label: { Label(launcher.title, systemImage: "arrow.up.right.square") }.buttonStyle(DynoButtonStyle())
                        .contextMenu { Button("Remove") { store.state.launchers.removeAll { $0.id == launcher.id }; store.changed() } }
                }
                Spacer()
                IconButton(symbol: "plus", label: "Add launcher") { addingLauncher.toggle() }
            }
            HStack {
                DynoTextField("Apple Shortcut name", text: $shortcutName)
                Button("Run") {
                    var components = URLComponents(string: "shortcuts://run-shortcut")!
                    components.queryItems = [.init(name: "name", value: shortcutName)]
                    if let url = components.url { NSWorkspace.shared.open(url) }
                }.buttonStyle(DynoButtonStyle()).disabled(shortcutName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if addingLauncher {
                HStack {
                    DynoTextField("Title", text: $launcherTitle).frame(width: 110)
                    DynoTextField("https:// or app URL scheme", text: $launcherURL)
                    Button("Add") {
                        guard let url = URL(string: launcherURL), ["https", "http", "shortcuts", "x-apple.systempreferences", "mailto"].contains(url.scheme?.lowercased() ?? "") else {
                            store.showToast("Use an https, http, shortcuts, mailto, or System Settings URL."); return
                        }
                        store.state.launchers.append(Launcher(title: launcherTitle, url: url.absoluteString))
                        store.changed(); launcherTitle = ""; launcherURL = ""; addingLauncher = false
                    }.buttonStyle(DynoButtonStyle()).disabled(launcherTitle.isEmpty || launcherURL.isEmpty)
                }
                Button("Choose an application…") {
                    let panel = NSOpenPanel()
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    panel.allowedContentTypes = [.applicationBundle]
                    panel.begin { response in
                        guard response == .OK, let url = panel.url else { return }
                        store.state.launchers.append(Launcher(title: url.deletingPathExtension().lastPathComponent, url: url.absoluteString))
                        store.changed(); addingLauncher = false
                    }
                }.buttonStyle(DynoButtonStyle())
            }
        }
    }
}
