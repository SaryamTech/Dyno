import AppKit
import Combine
import CoreGraphics
import DynoCore
import ServiceManagement
import UniformTypeIdentifiers
import UserNotifications

enum FocusSubtab: String, CaseIterable, Identifiable {
    case focus, breaks, timers, stopwatch
    var id: String { rawValue }
    var title: String {
        switch self {
        case .focus: return "Focus"
        case .breaks: return "Breaks"
        case .timers: return "Timers"
        case .stopwatch: return "Stopwatch"
        }
    }
}

@MainActor final class DynoStore: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var state: SavedState { didSet { syncTheme() } }
    /// Choosing any tab leaves the controls, so that Overview always leads back to the dashboard.
    @Published var tab: IslandTab = .overview { didSet { if showingControls { showingControls = false } else if tab != oldValue { arrange() } } }
    @Published var focusSubtab: FocusSubtab = .focus
    @Published var showingControls = false { didSet { if showingControls != oldValue { arrange() } } }
    @Published var expanded = false {
        didSet {
            guard expanded != oldValue else { return }
            if expanded { now = Date(); preparing = false; if hovering { hovering = false } }
            syncTheme()
            scheduleTick()
            arrange()
        }
    }
    /// Runs after every change that can move or resize the island. The window's owner sets it.
    var arranged: () -> Void = {}
    /// Syncs the opt-in local MCP server when preferences change. Wired by AppDelegate.
    var syncMCP: () -> Void = {}
    /// The first page exists for a moment without being visible. See `prepare`.
    @Published private(set) var preparing = false { didSet { if preparing != oldValue { syncTheme() } } }
    @Published var hovering = false { didSet { if hovering != oldValue { arranged() } } }
    @Published var metrics = IslandMetrics(frame: .zero, notchWidth: 0, headerHeight: 38) {
        didSet { if expanded { pageSize = CGSize(width: metrics.frame.width, height: metrics.frame.height - metrics.headerHeight) } }
    }
    /// The room below the header of the open island. It stays the same while the island closes.
    private(set) var pageSize = IslandLayout.glance.expandedSize
    /// The time the views show. It only moves while something on screen depends on it.
    @Published var now = Date()
    @Published var toast: String?
    @Published var fileImportCount = 0
    @Published var shelfBusy = false
    @Published var notificationStatus = "Not requested"
    @Published var loginError: String?
    @Published private(set) var loginEnabled = false
    @Published var eyeBreak = EyeBreakEngine()
    @Published var previewingSound = false { didSet { updateFocusSound() } }
    @Published var mcpRunning = false
    @Published var mcpError: String?
    var inFullscreenApp = false

    let theme: DynoThemeState
    let system = SystemService()
    let calendar = CalendarService()
    let media = MediaService()
    let monitor = SystemMonitor()
    private let soundEngine = FocusSoundEngine()
    private let storageQueue = DispatchQueue(label: "com.Saryam.Dyno.storage", qos: .utility)
    private var ticker: Timer?
    private var ticking = false
    private var saveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    var nextUpdateCheck = Date.distantPast
    private var lastSystemUpdate = Date.distantPast
    private var lastBluetoothUpdate = Date.distantPast
    private var lastCalendarUpdate = Date.distantPast
    private var lastCallCheck = Date.distantPast
    private var cachedCallActive = false
    private var storageWritable = true
    private var canScheduleNotifications = false
    let supportURL: URL
    var stateURL: URL { supportURL.appendingPathComponent("state.json") }
    var shelfURL: URL { supportURL.appendingPathComponent("Shelf", isDirectory: true) }

    var visibleTabs: [IslandTab] {
        IslandTab.allCases.filter { !state.preferences.isHidden($0) || $0 == .settings }
    }
    var nextTimer: Countdown? {
        state.timers.filter(\.isRunning).min { $0.remaining(at: now) < $1.remaining(at: now) }
    }
    /// Lays the first page out once after the start. The first time loads fonts and symbols, which nobody should have to wait for.
    func prepare() async {
        guard !expanded, !needsOnboarding else { return }
        preparing = true
        try? await Task.sleep(for: .milliseconds(200))
        preparing = false
    }
    func refreshLoginStatus() {
        let enabled = SMAppService.mainApp.status == .enabled
        if loginEnabled != enabled { loginEnabled = enabled }
    }
    private func syncTheme() {
        theme.sync(state.preferences, islandGlassy: expanded || preparing)
    }
    var needsOnboarding: Bool {
        !state.preferences.onboardingComplete || LegalDocuments.configuration.requiresAcceptance(savedVersion: state.preferences.acceptedLegalVersion)
    }
    var islandLayout: IslandLayout {
        guard !needsOnboarding else { return .onboarding }
        switch tab {
        case .overview: return showingControls ? .controls : .glance
        case .focus: return .focus
        case .shelf: return .shelf
        case .notes: return .notes
        case .settings: return .settings
        }
    }

    init(preview: Bool = false) {
        supportURL = preview ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) : DynoFolders.support
        let path = supportURL.appendingPathComponent("state.json")
        var startupError: String?
        let loaded: SavedState
        if FileManager.default.fileExists(atPath: path.path) {
            do {
                loaded = try JSONDecoder().decode(SavedState.self, from: Data(contentsOf: path))
            } catch {
                loaded = SavedState()
                startupError = "Saved state could not be read. Original preserved; open Data folder to recover."
            }
        } else { loaded = SavedState() }
        state = loaded
        theme = DynoThemeState(loaded.preferences, islandGlassy: false)
        super.init()
        calendar.integrationsEnabled = !needsOnboarding
        if preview { storageWritable = false; media.connected = false; calendar.integrationsEnabled = false; return }
        loginEnabled = SMAppService.mainApp.status == .enabled
        if startupError != nil { storageWritable = false }
        do { try FileManager.default.createDirectory(at: shelfURL, withIntermediateDirectories: true) }
        catch { startupError = "Cannot create Dyno’s local storage: \(error.localizedDescription)" }
        UNUserNotificationCenter.current().delegate = self
        Task { await updateNotificationStatus(); scheduleNotifications() }
        ticking = true
        system.watchPower { [weak self] in self?.refreshSystem(at: Date()) }
        wake()
        updateFocusSound()
        if let startupError { toast = startupError }
    }

    /// The dashboard's figures are read only while it is open, and no longer once it starts to close.
    private func arrange() {
        if expanded, islandLayout == .glance { monitor.start() } else { monitor.stop() }
        arranged()
    }
    /// A second while something counts or the island is open. Closed and quiet, twice a minute is enough for slow checks.
    var tickInterval: TimeInterval {
        if expanded || state.focus.clock.isRunning || state.timers.contains(where: \.isRunning) || state.preferences.eyeBreak.enabled || eyeBreak.isOnBreak { return 1 }
        return 30
    }
    private func scheduleTick() {
        guard ticking, ticker?.isValid != true || ticker?.timeInterval != tickInterval else { return }
        ticker?.invalidate()
        let timer = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick(Date()) } }
        timer.tolerance = tickInterval / 10
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }
    /// Catches up at once after sleep. Clocks count by the date, so nothing is lost while the Mac sleeps.
    func wake() {
        guard ticking else { return }
        tick(Date())
        scheduleTick()
    }

    func changed(reschedule: Bool = false) {
        now = Date()
        calendar.integrationsEnabled = !needsOnboarding
        updateFocusSound()
        syncMCP()
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.save()
        }
        if reschedule { scheduleNotifications() }
        scheduleTick()
        arrange()
    }

    func save() {
        guard storageWritable else { return }
        let snapshot = state, url = stateURL
        storageQueue.async { [weak self] in
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(snapshot).write(to: url, options: .atomic)
            } catch {
                let message = error.localizedDescription
                Task { @MainActor in self?.showToast("Could not save: \(message)") }
            }
        }
    }
    /// Flushes any pending write synchronously before Dyno terminates.
    func saveNow() {
        saveTask?.cancel()
        soundEngine.stop()
        save()
        storageQueue.sync {}
    }

    func tick(_ date: Date) {
        let counting = state.focus.clock.isRunning || state.timers.contains(where: \.isRunning) || (expanded && state.stopwatch.isRunning) || eyeBreak.isOnBreak
        if counting || (expanded && !Calendar.current.isDate(date, equalTo: now, toGranularity: .minute)) { now = date }
        var didChange = false
        for index in state.timers.indices where state.timers[index].isRunning {
            if state.timers[index].tick(at: date) {
                completion("\(state.timers[index].name) finished")
                didChange = true
            }
        }
        if state.focus.clock.isRunning, let phase = state.focus.tick(at: date) {
            completion("\(phase.title) complete · \(state.focus.phase.title) next")
            if phase == .work {
                if !needsOnboarding, state.preferences.logFocusToCalendar, let session = state.focus.history.last {
                    do { try calendar.logFocusSession(session) }
                    catch { showToast("Focus saved locally; calendar logging failed: \(error.localizedDescription)") }
                }
                if !needsOnboarding, state.preferences.showBreakScreen { NotificationCenter.default.post(name: .dynoBreakStarted, object: nil) }
            }
            didChange = true
        }
        if didChange { changed(reschedule: true) }
        guard !needsOnboarding else { return }

        // Smart 20-20-20 eye-break tracking (active only when enabled or mid-break).
        if state.preferences.eyeBreak.enabled || eyeBreak.isOnBreak {
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if state.preferences.eyeBreak.smartPauseOnCalls, date.timeIntervalSince(lastCallCheck) >= 3 {
                lastCallCheck = date
                cachedCallActive = SystemService.isMicrophoneInUse()
            }
            let wasWarning = eyeBreak.isWarning
            if let event = eyeBreak.tick(at: date, config: state.preferences.eyeBreak, idleSeconds: idle, inFullscreen: inFullscreenApp, callActive: cachedCallActive) {
                switch event {
                case .breakStarted:
                    NotificationCenter.default.post(name: .dynoEyeBreakStarted, object: nil)
                case .breakEnded:
                    if state.preferences.sound { NSSound(named: "Tink")?.play() }
                    showToast("Eye break complete · fresh eyes!")
                }
            }
            if wasWarning != eyeBreak.isWarning { arrange() }
        } else if eyeBreak.state != .disabled {
            eyeBreak.reset(at: date, config: state.preferences.eyeBreak)
        }

        if date.timeIntervalSince(lastSystemUpdate) > 10 {
            refreshSystem(at: date)
        }
        if date.timeIntervalSince(lastCalendarUpdate) > 60 {
            lastCalendarUpdate = date
            calendar.refresh()
        }
        checkForUpdateIfDue(date)
        media.keepCurrent(at: date, visible: expanded)
        scheduleTick()
    }

    private func refreshSystem(at date: Date) {
        guard !needsOnboarding else { return }
        lastSystemUpdate = date
        let previousBattery = system.battery
        let previouslyCharging = system.charging
        // IOBluetoothDevice queries can take seconds in bluetoothd; run off-main and only when needed.
        let pollBluetooth = state.preferences.bluetooth && ((expanded && islandLayout == .controls) || date.timeIntervalSince(lastBluetoothUpdate) > 60)
        if pollBluetooth { lastBluetoothUpdate = date }
        system.refreshAsync(includeBluetooth: pollBluetooth) { [weak self] in
            guard let self, let previousBattery, let battery = self.system.battery else { return }
            if previouslyCharging != self.system.charging { self.showToast(self.system.charging ? "Connected to power · \(battery)%" : "On battery · \(battery)%") }
            else if previousBattery > 20 && battery <= 20 && !self.system.charging { self.showToast("Battery is running low · \(battery)%") }
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    private func completion(_ message: String) {
        showToast(message)
        if state.preferences.sound && !canScheduleNotifications { NSSound(named: "Glass")?.play() }
    }

    func addTimer(name: String, minutes: Double) {
        guard minutes.isFinite, minutes > 0, minutes <= 1440 else { return }
        var timer = Countdown(name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Timer" : name, duration: minutes * 60)
        timer.start(at: Date())
        state.timers.append(timer)
        changed(reschedule: true)
    }
    func toggleTimer(_ id: UUID) {
        guard let index = state.timers.firstIndex(where: { $0.id == id }) else { return }
        if state.timers[index].completed { state.timers[index].restart(at: Date()) }
        else if state.timers[index].isRunning { state.timers[index].pause(at: Date()) }
        else { state.timers[index].start(at: Date()) }
        changed(reschedule: true)
    }
    func restartTimer(_ id: UUID) {
        guard let index = state.timers.firstIndex(where: { $0.id == id }) else { return }
        state.timers[index].restart(at: Date())
        changed(reschedule: true)
    }
    func deleteTimer(_ id: UUID) {
        state.timers.removeAll { $0.id == id }
        changed(reschedule: true)
    }
    func focusAction(_ action: String) {
        switch action {
        case "toggle": state.focus.toggle(at: Date())
        case "restart": state.focus.restart(at: Date())
        case "skip": state.focus.skip(at: Date())
        case "reset": state.focus.resetCycle()
        default: return
        }
        changed(reschedule: true)
    }

    // MARK: Smart Eye Breaks

    func startEyeBreakNow() {
        eyeBreak.startBreakNow(at: Date(), config: state.preferences.eyeBreak)
        scheduleTick()
        NotificationCenter.default.post(name: .dynoEyeBreakStarted, object: nil)
    }
    func snoozeEyeBreak(minutes: Int = 5) {
        eyeBreak.snooze(minutes: minutes, at: Date(), config: state.preferences.eyeBreak)
        showToast("Eye break snoozed for \(minutes)m")
        arrange()
    }
    func skipEyeBreak() {
        eyeBreak.skip(at: Date(), config: state.preferences.eyeBreak)
        arrange()
    }
    func toggleEyeBreakPause() {
        eyeBreak.togglePause(at: Date(), config: state.preferences.eyeBreak)
        arrange()
    }

    // MARK: Tasks & Notes

    /// Parses natural-language due dates ("Call Mom tomorrow 5pm") automatically before saving.
    func addTask(_ raw: String) {
        let parsed = NaturalTask.parse(raw)
        guard !parsed.title.isEmpty else { return }
        state.checklist.append(ChecklistItem(title: parsed.title, dueAt: parsed.dueAt))
        changed()
    }
    func addTask(title: String, dueAt: Date?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.checklist.append(ChecklistItem(title: trimmed, dueAt: dueAt))
        changed()
    }

    func clearFocusHistory() { state.focus.clearHistory(); changed() }

    private func updateFocusSound() {
        let active = !needsOnboarding && (previewingSound || (state.focus.phase == .work && state.focus.clock.isRunning))
        soundEngine.configure(
            sound: state.preferences.focusSound,
            enabled: active,
            volume: state.preferences.focusSoundVolume,
            bpm: state.preferences.metronomeBPM
        )
    }

    func requestNotifications() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await updateNotificationStatus()
            scheduleNotifications()
        } catch { showToast(error.localizedDescription) }
    }
    private func updateNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        canScheduleNotifications = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        notificationStatus = canScheduleNotifications ? "Enabled" : settings.authorizationStatus == .denied ? "Denied in System Settings" : "Not requested"
    }
    private func scheduleNotifications() {
        guard canScheduleNotifications else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        var clocks = state.timers.filter(\.isRunning)
        if state.focus.clock.isRunning { clocks.append(state.focus.clock) }
        for clock in clocks.sorted(by: { $0.remaining(at: now) < $1.remaining(at: now) }).prefix(60) {
            let content = UNMutableNotificationContent()
            content.title = "\(clock.name) complete"
            content.body = "Time for your next step."
            if state.preferences.sound { content.sound = .default }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, clock.remaining(at: Date())), repeats: false)
            center.add(.init(identifier: clock.id.uuidString, content: content, trigger: trigger)) { error in
                if let error { Task { @MainActor in self.showToast("Notification: \(error.localizedDescription)") } }
            }
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        refreshLoginStatus()
    }

    // MARK: Drop Shelf & Local File Tools

    func shelfFile(_ item: ShelfItem) -> URL { shelfURL.appendingPathComponent(item.storedName) }

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        fileImportCount += urls.count
        Task {
            for source in urls {
                let id = UUID()
                let storedName = "\(id.uuidString)-\(source.lastPathComponent)"
                let destination = shelfURL.appendingPathComponent(storedName)
                do {
                    try await Task.detached(priority: .userInitiated) {
                        let accessed = source.startAccessingSecurityScopedResource()
                        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
                        try FileManager.default.copyItem(at: source, to: destination)
                    }.value
                    state.shelf.append(ShelfItem(id: id, filename: source.lastPathComponent, storedName: storedName))
                    changed()
                } catch { showToast("Import failed: \(error.localizedDescription)") }
                fileImportCount -= 1
            }
        }
    }

    /// Runs an offline PDF or image transformation off the main thread and puts the resulting file(s) straight onto the shelf.
    func runShelfTool(_ successMessage: @escaping @Sendable ([URL]) -> String, work: @escaping @Sendable (URL) throws -> [URL]) {
        guard !shelfBusy else { return }
        shelfBusy = true
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("dyno-tool-\(UUID().uuidString)", isDirectory: true)
        let targetShelfURL = shelfURL
        Task {
            defer {
                try? FileManager.default.removeItem(at: tempDir)
                shelfBusy = false
            }
            do {
                let produced: [(ShelfItem, URL)] = try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                    let outputs = try work(tempDir)
                    var items: [(ShelfItem, URL)] = []
                    for output in outputs {
                        let id = UUID()
                        let filename = output.lastPathComponent
                        let storedName = "\(id.uuidString)-\(filename)"
                        let destination = targetShelfURL.appendingPathComponent(storedName)
                        try FileManager.default.copyItem(at: output, to: destination)
                        items.append((ShelfItem(id: id, filename: filename, storedName: storedName), destination))
                    }
                    return items
                }.value
                for (item, _) in produced { state.shelf.append(item) }
                changed()
                showToast(successMessage(produced.map(\.1)))
            } catch {
                showToast(error.localizedDescription)
            }
        }
    }

    func removeShelfItem(_ item: ShelfItem) {
        do {
            if FileManager.default.fileExists(atPath: shelfFile(item).path) { try FileManager.default.removeItem(at: shelfFile(item)) }
            state.shelf.removeAll { $0.id == item.id }
            changed()
        } catch { showToast(error.localizedDescription) }
    }
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            if response == .OK { self?.importFiles(panel.urls) }
        }
    }
    func exportHistory() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Dyno-focus.csv"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            let formatter = ISO8601DateFormatter()
            let rows = self.state.focus.history.map { session in
                let title = session.task.replacingOccurrences(of: "\"", with: "\"\"")
                return "\(formatter.string(from: session.endedAt)),\(Int(session.duration)),\"\(title)\""
            }
            do { try (["ended_at,duration_seconds,task"] + rows).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8) }
            catch { self.showToast(error.localizedDescription) }
        }
    }
}

extension Notification.Name {
    static let dynoSetupFinished = Notification.Name("dynoSetupFinished")
    static let dynoShowWelcome = Notification.Name("dynoShowWelcome")
    static let dynoBreakStarted = Notification.Name("dynoBreakStarted")
    static let dynoEyeBreakStarted = Notification.Name("dynoEyeBreakStarted")
}
