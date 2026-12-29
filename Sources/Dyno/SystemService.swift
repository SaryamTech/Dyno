import AppKit
import CoreAudio
import EventKit
import IOBluetooth
import IOKit.ps
import DynoCore

@MainActor final class SystemService: ObservableObject {
    @Published var battery: Int?
    @Published var charging = false
    @Published var volume: Float = 0
    @Published var hasVolumeControl = false
    @Published var outputName = ""
    @Published var microphoneMuted = false
    @Published var hasMicrophoneControl = false
    @Published var devices: [String] = []
    @Published var error: String?
    private var powerSource: CFRunLoopSource?

    /// Calls back when the charger is connected or removed, or the battery level moves.
    func watchPower(_ changed: @escaping () -> Void) {
        powerChanged = changed
        guard powerSource == nil, let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let service = Unmanaged<SystemService>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { service.powerChanged() }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerSource = source
    }
    private var powerChanged: () -> Void = {}
    deinit { if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes) } }

    func refresh(includeBluetooth: Bool = false) {
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            var level: Int?, connected = false
            for source in sources {
                guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let current = description[kIOPSCurrentCapacityKey] as? Int,
                      let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
                level = min(100, max(0, current * 100 / maximum))
                connected = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            }
            update(\.battery, level)
            update(\.charging, connected)
        }
        let output: Float? = defaultDevice(input: false).flatMap { read($0, selector: kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain) }
        if let output { update(\.volume, output) }
        update(\.hasVolumeControl, output != nil)
        let name: Unmanaged<CFString>? = defaultDevice(input: false).flatMap { read($0, selector: kAudioObjectPropertyName, element: kAudioObjectPropertyElementMain) }
        update(\.outputName, name?.takeRetainedValue() as String? ?? "")
        let muted: UInt32? = defaultDevice(input: true).flatMap { read($0, selector: kAudioDevicePropertyMute, element: kAudioObjectPropertyElementMain, input: true) }
        if let muted { update(\.microphoneMuted, muted != 0) }
        update(\.hasMicrophoneControl, muted != nil)
        update(\.devices, includeBluetooth ? (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter { $0.isConnected() }.map { $0.name ?? "Bluetooth device" } : [])
    }
    /// Publishes only what is new, because every assignment redraws the views that watch.
    private func update<Value: Equatable>(_ path: ReferenceWritableKeyPath<SystemService, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }
    private func defaultDevice(input: Bool) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr && device != 0 ? device : nil
    }
    private func read<Value>(_ device: AudioDeviceID, selector: AudioObjectPropertySelector, element: AudioObjectPropertyElement, input: Bool = false) -> Value? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, mElement: element)
        var size = UInt32(MemoryLayout<Value>.size)
        let pointer = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<Value>.alignment)
        defer { pointer.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, pointer) == noErr else { return nil }
        return pointer.load(as: Value.self)
    }
    func setVolume(_ value: Float) {
        guard let device = defaultDevice(input: false) else { return }
        write(device, selector: kAudioDevicePropertyVolumeScalar, value: max(0, min(1, value)), input: false)
        if error == nil { volume = max(0, min(1, value)) }
    }
    func toggleMicrophone() {
        guard let device = defaultDevice(input: true) else { return }
        write(device, selector: kAudioDevicePropertyMute, value: UInt32(microphoneMuted ? 0 : 1), input: true)
        if error == nil { microphoneMuted.toggle() }
    }
    private func write<Value>(_ device: AudioDeviceID, selector: AudioObjectPropertySelector, value: Value, input: Bool) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var value = value
        let status = withUnsafePointer(to: &value) { pointer in
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Value>.size), pointer)
        }
        if status != noErr { error = "Audio device does not permit this control (\(status))." }
        else { error = nil }
    }
}

struct UpcomingEvent: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var calendar = ""
    var meetingURL: URL?

    /// “Now”, “In 12 min”, or the clock time for anything an hour or more away.
    func timing(at now: Date) -> String {
        if end <= now { return "Ended · \(end.formatted(date: .omitted, time: .shortened))" }
        if start <= now { return "Now · until \(end.formatted(date: .omitted, time: .shortened))" }
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        let clock = start.formatted(date: .omitted, time: .shortened)
        if minutes < 60 { return "In \(minutes) min · \(clock)" }
        return Calendar.current.isDate(start, inSameDayAs: now) ? clock : "\(start.formatted(.dateTime.weekday(.abbreviated))) \(clock)"
    }
}

struct ReminderItem: Identifiable, Equatable {
    var id: String
    var title: String
}

@MainActor final class CalendarService: ObservableObject {
    @Published var events: [UpcomingEvent] = []
    @Published var reminders: [ReminderItem] = []
    @Published var error: String?
    @Published var eventsAllowed = false
    @Published var remindersAllowed = false
    private let store = EKEventStore()
    private var refreshToken: NSObjectProtocol?
    var integrationsEnabled = true

    init() {
        refreshToken = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }
    func requestEvents() async {
        do { _ = try await store.requestFullAccessToEvents(); refresh() }
        catch { self.error = error.localizedDescription }
    }
    func requestReminders() async {
        do { _ = try await store.requestFullAccessToReminders(); refresh() }
        catch { self.error = error.localizedDescription }
    }
    func refresh() {
        guard integrationsEnabled else { return }
        update(\.eventsAllowed, EKEventStore.authorizationStatus(for: .event) == .fullAccess)
        update(\.remindersAllowed, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess)
        update(\.events, eventsAllowed ? Array(upcoming(days: 1).prefix(5)) : [])
        if remindersAllowed {
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: Date().addingTimeInterval(86400), calendars: nil)
            store.fetchReminders(matching: predicate) { [weak self] values in
                let items = (values ?? []).prefix(8).map { ReminderItem(id: $0.calendarItemIdentifier, title: $0.title ?? "Reminder") }
                Task { @MainActor in self?.update(\.reminders, items) }
            }
        } else { update(\.reminders, []) }
    }
    private func update<Value: Equatable>(_ path: ReferenceWritableKeyPath<CalendarService, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }
    /// The next events without those that have ended since they were read.
    func events(at now: Date) -> [UpcomingEvent] { events.filter { $0.end > now } }
    /// Timed events from now on, soonest first. Design previews bring their own.
    func upcoming(days: Int) -> [UpcomingEvent] {
        guard integrationsEnabled else { return events }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(Double(days) * 86400), calendars: nil)
        return store.events(matching: predicate).filter { $0.endDate > now && !$0.isAllDay }.sorted { $0.startDate < $1.startDate }.map { event in
            UpcomingEvent(id: "\(event.eventIdentifier ?? UUID().uuidString)-\(event.startDate.timeIntervalSince1970)", title: event.title ?? "Event", start: event.startDate, end: event.endDate, calendar: event.calendar?.title ?? "", meetingURL: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]))
        }
    }
    func completeReminder(_ item: ReminderItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted = true
        do { try store.save(reminder, commit: true); refresh() }
        catch { self.error = error.localizedDescription }
    }
    func logFocusSession(_ session: FocusSession) throws {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let calendar = store.defaultCalendarForNewEvents, calendar.allowsContentModifications else {
            throw MediaError.message("Calendar access or a writable default calendar is unavailable.")
        }
        let start = session.endedAt.addingTimeInterval(-session.duration)
        let marker = URL(string: "dyno://focus/\(session.id.uuidString)")!
        let predicate = store.predicateForEvents(withStart: start.addingTimeInterval(-1), end: session.endedAt.addingTimeInterval(1), calendars: [calendar])
        guard !store.events(matching: predicate).contains(where: { $0.url == marker }) else { return }
        let event = EKEvent(eventStore: store)
        event.title = session.task.isEmpty ? "Dyno · Focus" : "Dyno · \(session.task)"
        event.startDate = start
        event.endDate = session.endedAt
        event.calendar = calendar
        event.url = marker
        event.notes = "Completed focus session logged by Dyno."
        try store.save(event, span: .thisEvent, commit: true)
    }
}
