import AppKit
import DynoCore
import SwiftUI

/// The launcher's state: which page is open, what is typed, what is selected and which overlay is showing.
@MainActor final class LauncherModel: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { queryChanged() } } }
    @Published private(set) var tab = LauncherTab.all
    @Published var showsAskTab = false
    @Published private(set) var pages: [LauncherPage] = []
    @Published private(set) var sections: [LauncherSection] = []
    @Published var selection: String? { didSet { if selection != oldValue { makeDetail() } } }
    /// What the pane beside the list shows. It is made when the selection or the rows change, not while drawing.
    @Published private(set) var detail: LauncherDetail?
    @Published private(set) var empty: LauncherEmpty?
    @Published private(set) var loading = false
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    /// The action drawer: nil when closed.
    @Published var drawer: Drawer?
    @Published private(set) var confirming: LauncherAction?
    /// Whether Option is held, which shows ⌥1–9 on the first nine rows.
    @Published private(set) var showsNumbers = false
    /// Whether Command is held, which shows ⌘1–6 on the footer tabs.
    @Published private(set) var showsTabNumbers = false
    /// Goes up with every new set of rows.
    private(set) var revision = 0
    /// Goes up when the list should scroll to the selection.
    @Published private(set) var scrollRequest = 0
    /// The last step between pages, for the short slide: 1 is forward, -1 is back.
    @Published private(set) var step = Step()
    struct Step: Equatable { var number = 0, direction = 1 }

    struct Drawer { var actions: [LauncherAction]; var filter = ""; var selection = 0
        var visible: [LauncherAction] {
            let query = SearchQuery(filter)
            return query.isEmpty ? actions : actions.filter { query.score(SearchText($0.title)) != nil }
        }
    }

    /// Closes the launcher because its work is done.
    var hide: () -> Void = {}
    /// Closes it and keeps the open page for a while.
    var putAside: () -> Void = {}
    var openSettings: () -> Void = {}
    /// Shows a short message after the launcher has closed.
    var notify: (String) -> Void = { _ in }
    /// Tells VoiceOver something that no change of focus would.
    var announce: (String) -> Void = { _ in }
    var record: (LauncherItem, String) -> Void = { _, _ in }
    private var sources: [LauncherTab: LauncherSource] = [:]
    private var rows: [LauncherItem] = []
    private var rowsByID: [String: Int] = [:]
    private var firstNine: [String: Int] = [:]
    private var cachedSourceID: ObjectIdentifier?
    private var cachedStamp: Int?
    private var cachedQuery: String?
    private var lastScrollTime: TimeInterval = -.infinity
    private var messageTask: Task<Void, Never>?
    private(set) var isVisible = false

    var source: LauncherSource? {
        guard let page = pages.last else { return sources[tab] }
        if case .list(let source) = page.content { return source }
        return nil
    }
    var pageView: AnyView? {
        switch pages.last?.content {
        case .view(let view): return view
        case .form(let form): return AnyView(FormView(model: form))
        case .list, nil: return nil
        }
    }
    var selectedItem: LauncherItem? { selection.flatMap { rowsByID[$0].map { rows[$0] } } }
    var prompt: String { source?.prompt ?? "" }
    /// What can be done with the selected row or the open page.
    var currentActions: [LauncherAction] { source == nil ? pages.last?.actions?() ?? [] : selectedItem?.actions() ?? empty?.action.map { [$0] } ?? [] }

    func configure(_ sources: [LauncherTab: LauncherSource]) { self.sources = sources }

    // MARK: Opening and moving between pages

    /// The pointer counts from where it rests now, so that its first movement already selects.
    func willShow(pointer: CGPoint = NSEvent.mouseLocation) {
        isVisible = true
        if drawer != nil { drawer = nil }
        if message != nil { message = nil }
        source?.activate()
        attach()
        let keepSelection = !pages.isEmpty
        if let source, let stamp = source.stateStamp,
           cachedSourceID == ObjectIdentifier(source), cachedStamp == stamp, cachedQuery == query, !rows.isEmpty {
            if !keepSelection {
                followsTop = false
                if selection != rows.first?.id { selection = rows.first?.id; scrollRequest += 1 }
            }
        } else {
            reload(keepSelection: keepSelection)
        }
        pointerSeen = pointer
    }
    /// Prepares the clean Home list off-screen after closing so the next opening is instantaneous.
    func prewarmHome() {
        guard !isVisible, pages.isEmpty, tab == .all, query.isEmpty else { return }
        if let source, let stamp = source.stateStamp,
           cachedSourceID == ObjectIdentifier(source), cachedStamp == stamp, cachedQuery == query, !rows.isEmpty {
            return
        }
        reload(keepSelection: false)
    }
    /// The window has started to go. What it shows stays until `didHide`.
    func willHide() {
        guard isVisible else { return }
        isVisible = false
        modifiersChanged([])
        waitingKeys = []
        source?.changed = nil
        source?.deactivate()
        for page in pages { page.hidden?() }
    }
    func didHide(keepingPages: Bool = false) {
        willHide()
        if drawer != nil { drawer = nil }
        cancelConfirmation()
        if busy { busy = false }
        if !keepingPages || pages.isEmpty { startOver() }
    }
    /// Back to the first page. A form with unsaved text stays, with the pages below it.
    func startOver() {
        dropPages()
        let nextQuery = pages.last?.query ?? ""
        if query != nextQuery { query = nextQuery }
        if pages.isEmpty, tab != .all { tab = .all }
    }
    private func dropPages() { while let page = pages.last, page.form?.isEdited != true { pages.removeLast(); page.closed?() } }
    /// Leaves pages at once, or asks when that would lose what was typed into a form.
    private func leaving(_ pages: ArraySlice<LauncherPage>, _ leave: @escaping () -> Void) {
        guard pages.contains(where: { $0.form?.isEdited == true }) else { leave(); return }
        confirm(LauncherAction("Discard changes", "trash", confirmation: .init(title: "Discard your changes?", detail: "What you typed into this form has not been saved.", button: "Discard"), after: .stay) { leave() })
    }
    var visibleTabs: [LauncherTab] { LauncherTab.visible(chatEnabled: showsAskTab) }

    func open(_ tab: LauncherTab, keepingQuery: Bool = true) { leaving(pages[...]) { [self] in show(tab, keepingQuery) } }
    private func show(_ tab: LauncherTab, _ keepingQuery: Bool) {
        leaveSource()
        while !pages.isEmpty { pages.removeLast().closed?() }
        let tabs = LauncherTab.allCases
        moved((tabs.firstIndex(of: tab) ?? 0) < (tabs.firstIndex(of: self.tab) ?? 0) ? -1 : 1)
        self.tab = tab
        if !keepingQuery { query = "" }
        enterSource()
    }
    func cycleTab(_ direction: Int) {
        let tabs = visibleTabs
        guard !tabs.isEmpty else { return }
        open(tabs[((tabs.firstIndex(of: tab) ?? 0) + direction + tabs.count) % tabs.count])
    }
    func push(_ title: String, form: FormModel) { push(LauncherPage(title: title, content: .form(form))) }
    func push(_ title: String, _ source: LauncherSource) { push(LauncherPage(title: title, content: .list(source))) }
    @discardableResult func push(_ title: String, closed: (@MainActor () -> Void)? = nil, hidden: (@MainActor () -> Void)? = nil, view: some View) -> UUID {
        let page = LauncherPage(title: title, content: .view(AnyView(view)), hidden: hidden, closed: closed)
        push(page)
        return page.id
    }
    /// Gives an open page other content, for extensions that decide late what to show.
    func replace(_ id: UUID, title: String, content: LauncherPage.Content, actions: (@MainActor () -> [LauncherAction])? = nil) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let isTop = index == pages.count - 1
        if isTop { leaveSource() }
        pages[index].title = title
        pages[index].content = content
        pages[index].actions = actions
        if isTop { enterSource() }
    }
    private func push(_ page: LauncherPage) {
        leaveSource()
        if pages.isEmpty { rootQuery = query } else { pages[pages.count - 1].query = query }
        pages.append(page)
        moved(1)
        query = ""
        enterSource()
    }
    private var rootQuery = ""
    /// One page back, as the user asks for it.
    func back() { leaving(pages.suffix(1)) { [self] in pop() } }
    func pop() {
        guard !pages.isEmpty else { return }
        leaveSource()
        pages.removeLast().closed?()
        moved(-1)
        query = pages.last?.query ?? rootQuery
        enterSource()
    }
    /// Back to the first page, or to a form with unsaved text.
    func popAll() { while let page = pages.last, page.form?.isEdited != true { pop() } }

    private func moved(_ direction: Int) { step = Step(number: step.number + 1, direction: direction) }
    private func leaveSource() { waitingKeys = []; source?.changed = nil; source?.deactivate(); drawer = nil; cancelConfirmation() }
    private func enterSource() {
        guard isVisible else { return }
        source?.activate()
        attach()
        reload(keepSelection: false)
    }
    private func attach() { source?.changed = { [weak self] in self?.reload(keepSelection: true) } }

    // MARK: Rows

    /// The first row stays selected while results arrive, until the user moves the selection.
    private var followsTop = false
    /// Keys that need a row and came before the rows did.
    private var waitingKeys: [NSEvent] = []
    private func queryChanged() { waitingKeys = []; if isVisible { reload(keepSelection: false) } }
    func reload(keepSelection: Bool) {
        guard let source else {
            if !sections.isEmpty { sections = [] }
            rows = []; rowsByID = [:]; firstNine = [:]; cachedSourceID = nil; cachedStamp = nil; cachedQuery = nil
            if empty != nil { empty = nil }
            if loading { loading = false }
            makeDetail(); return
        }
        if !keepSelection { followsTop = true }
        var fresh = source.sections(for: query).filter { !$0.items.isEmpty }
        if source.awaitsResults { return }
        defer { answerKeys() }
        let previous = selection, keepSelection = keepSelection && !followsTop
        if !source.isLoading { followsTop = false }
        for index in fresh.indices { fresh[index].id = index }
        revision += 1
        sections = fresh
        let flat = fresh.flatMap(\.items)
        rows = flat
        var byID: [String: Int] = [:]
        byID.reserveCapacity(flat.count)
        for (index, item) in flat.enumerated() where byID[item.id] == nil { byID[item.id] = index }
        rowsByID = byID
        if source.columns == 1 {
            var map: [String: Int] = [:]
            map.reserveCapacity(min(9, flat.count))
            for (index, item) in flat.prefix(9).enumerated() { map[item.id] = index + 1 }
            firstNine = map
        } else {
            firstNine = [:]
        }
        cachedSourceID = ObjectIdentifier(source)
        cachedStamp = source.stateStamp
        cachedQuery = query
        if loading != source.isLoading { loading = source.isLoading }
        if flat.isEmpty { empty = source.empty(for: query) } else if empty != nil { empty = nil }
        if keepSelection, let previous, byID[previous] != nil { makeDetail(); return }
        if selection == flat.first?.id { makeDetail() } else { selection = flat.first?.id }
        scrollRequest += 1
    }
    private func answerKeys() {
        let keys = waitingKeys
        waitingKeys = []
        for key in keys { _ = handle(key) }
    }
    private func needsRow(_ combination: KeyCombination) -> Bool {
        [Key.returnKey, Key.enter, Key.up, Key.down, Key.pageUp, Key.pageDown].contains(combination.key) || combination == .command(Key.k)
            || combination.modifiers == .option && Key.digits.contains(combination.key)
            || !combination.modifiers.isEmpty && selectedItem?.actions().contains { $0.shortcut == combination } == true
    }
    private func makeDetail() {
        let showsItemDetail = source?.showsDetail == true || selectedItem?.id.hasPrefix("micro:") == true
        let new = showsItemDetail ? selectedItem?.detail?() : nil
        if new != nil || detail != nil { detail = new }
    }
    /// Records active scroll wheel/trackpad motion so accidental hover jitter does not steal selection mid-scroll.
    func didScroll(at timestamp: TimeInterval) { lastScrollTime = timestamp }
    private var isScrolling: Bool { ProcessInfo.processInfo.systemUptime - lastScrollTime < 0.22 }
    /// The pointer is over a row. It selects only when it has moved, not when the list has moved under it.
    func pointer(over id: String, at place: CGPoint = NSEvent.mouseLocation) {
        guard !isScrolling else { pointerSeen = place; return }
        if pointerMoved(to: place), selection != id { selection = id; followsTop = false }
    }
    func pointer(overAction index: Int, at place: CGPoint = NSEvent.mouseLocation) {
        guard !isScrolling else { pointerSeen = place; return }
        if pointerMoved(to: place), drawer?.selection != index { drawer?.selection = index }
    }
    private func pointerMoved(to place: CGPoint) -> Bool {
        defer { pointerSeen = place }
        return pointerSeen.map { $0 != place } ?? false
    }
    private var pointerSeen: CGPoint?
    func move(_ step: Int) {
        guard !rows.isEmpty else { return }
        let current = selection.flatMap { rowsByID[$0] } ?? 0
        let next = current + step
        // One step past the end wraps around; larger steps stop there.
        let target = abs(step) == 1 ? (next + rows.count) % rows.count : min(rows.count - 1, max(0, next))
        selection = rows[target].id
        followsTop = false
        scrollRequest += 1
        announce([rows[target].title, rows[target].kind, "\(target + 1) of \(rows.count)"].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    // MARK: Actions

    func performPrimary() {
        if let item = selectedItem { if let action = item.actions().first { perform(action, for: item) } }
        else if let action = empty?.action { perform(action) }
    }
    /// A click on a row.
    func choose(_ id: String) {
        selection = id
        performPrimary()
    }
    func perform(row index: Int) {
        guard rows.indices.contains(index) else { return }
        selection = rows[index].id
        performPrimary()
    }
    func toggleDrawer() {
        if drawer != nil { drawer = nil; return }
        let actions = currentActions
        guard !actions.isEmpty else { return }
        drawer = Drawer(actions: actions)
        announce("Actions, \(actions[0].title), 1 of \(actions.count)")
    }
    func performFromDrawer() {
        guard let drawer, drawer.visible.indices.contains(drawer.selection) else { return }
        perform(drawer.visible[drawer.selection], for: selectedItem)
    }
    func perform(_ action: LauncherAction, for item: LauncherItem? = nil, confirmed: Bool = false) {
        drawer = nil
        if action.confirmation != nil, !confirmed { confirm(action); return }
        confirming = nil
        if let item = item ?? selectedItem { record(item, pages.isEmpty ? query : "") }
        // Closing first gives the keyboard back to the app the action is for.
        if action.after == .close { hide() }
        busy = action.after != .close
        Task {
            do {
                try await action.run()
                if action.after == .reload { reload(keepSelection: true) }
            } catch is CancellationError {
            } catch { report(error.localizedDescription) }
            busy = false
        }
    }
    func confirm(_ action: LauncherAction) {
        drawer = nil
        confirming = action
        if let question = action.confirmation { announce("\(question.title) \(question.detail) Command-Return confirms, Escape cancels.") }
    }
    func confirm() { if let action = confirming { perform(action, confirmed: true) } }
    func cancelConfirmation() {
        guard let action = confirming else { return }
        confirming = nil
        action.cancelled?()
    }

    /// A line in the launcher while it is open, or a notice on the screen once it has closed.
    func report(_ text: String) {
        guard isVisible else { notify(text); return }
        message = text
        announce(text)
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.message = nil }
        }
    }

    // MARK: Keyboard

    func modifiersChanged(_ flags: NSEvent.ModifierFlags) {
        let mods = flags.intersection([.command, .shift, .option, .control])
        let rowHeld = mods == .option && source?.columns == 1 && drawer == nil && confirming == nil
        let tabHeld = mods == .command && drawer == nil && confirming == nil
        if rowHeld != showsNumbers { showsNumbers = rowHeld }
        if tabHeld != showsTabNumbers { showsTabNumbers = tabHeld }
    }
    func number(of id: String) -> Int? { showsNumbers ? firstNine[id] : nil }

    /// Handles keys before the text field sees them. Returns false for everything that is ordinary typing.
    func handle(_ event: NSEvent) -> Bool {
        let combination = KeyCombination(event)
        let plain = combination.modifiers.isEmpty
        if confirming != nil {
            if plain, combination.key == Key.escape { cancelConfirmation(); return true }
            // Plain Return does nothing, so pressing it twice in a hurry is safe.
            if [Key.returnKey, Key.enter].contains(combination.key), combination.modifiers == .command, !event.isARepeat { confirm(); return true }
            return true
        }
        switch combination {
        case .command(Key.comma): openSettings(); return true
        // Quits the app a row stands for. Otherwise it closes the launcher; Dyno itself quits from the menu bar.
        case .command(Key.q) where !currentActions.contains { $0.shortcut == combination }, .command(Key.w): putAside(); return true
        default: break
        }
        // Bidirectional Command+1..6 tab switching works from every tab and sub-page (including Settings and empty tabs).
        if combination.modifiers == .command, let index = Key.digits.firstIndex(of: combination.key) {
            let tabs = visibleTabs
            if tabs.indices.contains(index) {
                drawer = nil
                open(tabs[index])
                return true
            }
        }
        if drawer != nil { return handleInDrawer(combination, event) }
        if source?.awaitsResults == true, needsRow(combination) { if !event.isARepeat { waitingKeys.append(event) }; return true }
        if plain, combination.key == Key.escape {
            if !pages.isEmpty, query.isEmpty { back() } else if !query.isEmpty { query = "" } else { hide() }
            return true
        }
        if combination == .command(Key.k), !currentActions.isEmpty { toggleDrawer(); return true }
        guard source != nil else {
            let actions = currentActions
            if plain, combination.key == Key.returnKey, let first = actions.first, !event.isARepeat { perform(first); return true }
            guard let action = actions.first(where: { $0.shortcut == combination }) else { return false }
            perform(action)
            return true
        }
        let columns = source?.columns ?? 1
        switch (combination.key, combination.modifiers) {
        case (Key.down, []), (Key.n, .control): move(columns)
        case (Key.up, []), (Key.p, .control): move(-columns)
        case (Key.right, []) where columns > 1: move(1)
        case (Key.left, []) where columns > 1: move(-1)
        case (Key.pageDown, []): move(9 * columns)
        case (Key.pageUp, []): move(-9 * columns)
        case (Key.down, .command): move(rows.count)
        case (Key.up, .command): move(-rows.count)
        case (Key.tab, []) where pages.isEmpty: cycleTab(1)
        case (Key.tab, .shift) where pages.isEmpty: cycleTab(-1)
        case (Key.returnKey, []), (Key.enter, []): if !event.isARepeat { performPrimary() }
        case (Key.returnKey, .command): if let item = selectedItem { let actions = item.actions(); if actions.count > 1 { perform(actions[1], for: item) } }
        case (Key.delete, []) where query.isEmpty && !pages.isEmpty: back()
        default:
            if combination.modifiers == .option, let number = Key.digits.firstIndex(of: combination.key) { perform(row: number); return true }
            guard !combination.modifiers.isEmpty, combination.modifiers != .shift, let item = selectedItem, let action = item.actions().first(where: { $0.shortcut == combination }) else { return false }
            perform(action, for: item)
        }
        return true
    }
    private func handleInDrawer(_ combination: KeyCombination, _ event: NSEvent) -> Bool {
        guard var open = drawer else { return false }
        switch (combination.key, combination.modifiers) {
        case (Key.escape, []), (Key.k, .command): drawer = nil; return true
        case (Key.down, []), (Key.n, .control): open.selection = min(open.visible.count - 1, open.selection + 1)
        case (Key.up, []), (Key.p, .control): open.selection = max(0, open.selection - 1)
        case (Key.returnKey, []), (Key.enter, []): if !event.isARepeat { performFromDrawer() }; return true
        case (Key.delete, []): if !open.filter.isEmpty { open.filter.removeLast(); open.selection = 0 }
        default:
            if let action = open.actions.first(where: { $0.shortcut == combination }) { perform(action, for: selectedItem); return true }
            guard combination.modifiers.isEmpty || combination.modifiers == .shift, let text = event.characters, !text.isEmpty, text.unicodeScalars.allSatisfy({ $0.value >= 32 && !(0xF700...0xF8FF).contains($0.value) }) else { return true }
            open.filter += text
            open.selection = 0
        }
        drawer = open
        if open.visible.indices.contains(open.selection) { announce("\(open.visible[open.selection].title), \(open.selection + 1) of \(open.visible.count)") } else { announce("No action matches.") }
        return true
    }
}
