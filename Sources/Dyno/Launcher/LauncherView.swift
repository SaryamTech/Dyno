import AppKit
import DynoCore
import SwiftUI

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @Environment(\.dynoAccent) private var accent
    @Environment(\.dynoReducesMotion) private var reducesMotion
    private var motion: Animation? { reducesMotion ? nil : .spring(response: 0.26, dampingFraction: 0.9) }
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 0) {
            searchLine
            Rectangle().fill(DynoPalette.hairline).frame(height: 1)
            Group {
                if let view = model.pageView { view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).id(model.pages.last?.id) }
                else if let empty = model.empty { LauncherEmptyView(empty: empty, loading: model.loading) { model.performPrimary() } }
                else { ResultsView(model: model, revision: model.revision, selection: model.selection, scrollRequest: model.scrollRequest, showsNumbers: model.showsNumbers, accent: accent).equatable() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(PageSlide(step: model.step, still: motion == nil))
            .clipped()
            Rectangle().fill(DynoPalette.hairline).frame(height: 1)
            footer
        }
        .overlay {
            // The list steps back while the drawer has the keyboard.
            if model.drawer != nil { DynoPalette.canvas.opacity(0.55).contentShape(Rectangle()).onTapGesture { model.drawer = nil }.transition(.opacity).accessibilityHidden(true) }
        }
        .overlay(alignment: .trailing) {
            if model.drawer != nil { ActionDrawer(model: model).transition(.move(edge: .trailing).combined(with: .opacity)) }
        }
        .overlay { if let action = model.confirming { ConfirmationCard(action: action, model: model).transition(.opacity) } }
        .animation(motion, value: model.drawer != nil)
        .animation(motion, value: model.confirming != nil)
        // Every control of a page looks like Dyno’s own unless it says otherwise, and draws its own focus cue.
        .buttonStyle(DynoButtonStyle()).focusEffectDisabled()
        .clipShape(shape)
        .background { DynoBackdrop(outline: shape) }
        .overlay(shape.strokeBorder(DynoPalette.ink.opacity(0.13)).allowsHitTesting(false))
        .font(.system(size: 13))
    }

    // MARK: Search line

    private var searchLine: some View {
        HStack(spacing: 12) {
            if let page = model.pages.last {
                Button { model.back() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        Text(page.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(accent.color).padding(.horizontal, 10).frame(height: 26)
                    .background(accent.color.opacity(0.12), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).focusable(false).fixedSize().accessibilityLabel("Back from \(page.title)")
            } else { DynoLogoView(animated: false).frame(width: 26, height: 26).accessibilityHidden(true) }
            if model.source != nil {
                SearchField(text: $model.query, prompt: model.prompt, model: model).frame(height: 28)
            } else { Spacer(minLength: 0) }
            if model.busy || (model.loading && model.empty == nil) { ProgressView().controlSize(.small).accessibilityLabel("Working") }
        }
        .padding(.horizontal, 18).frame(height: 56)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 2) {
            ForEach(LauncherTab.allCases) { tab in
                let selected = tab == model.tab && model.pages.isEmpty
                Button { model.open(tab) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbol).font(.system(size: 12, weight: .medium))
                        if selected { Text(tab.title).font(.system(size: 12, weight: .semibold)).fixedSize() }
                    }
                    .foregroundStyle(selected ? accent.color : DynoPalette.secondary)
                    .padding(.horizontal, selected ? 10 : 8).frame(height: 26)
                    .background { if selected { Capsule().fill(accent.color.opacity(0.12)).matchedGeometryEffect(id: "tab", in: tabs) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).help(tab.title)
                .accessibilityLabel(tab.title).accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            .animation(motion, value: model.step)
            Spacer(minLength: 12)
            if let message = model.message {
                Text(message).font(.system(size: 12, weight: .medium)).lineLimit(2).multilineTextAlignment(.trailing).foregroundStyle(accent.color).help(message)
            } else if let first = model.currentActions.first, model.empty == nil {
                hint(first.title, "↩") { model.perform(first) }
                hint("Actions", "⌘K") { model.toggleDrawer() }
                if model.source?.columns == 1 { hint("Pick", "⌘1–9") {}.allowsHitTesting(false).accessibilityHidden(true).help("Command with a number opens one of the first nine rows.") }
            }
        }
        .padding(.horizontal, 12).frame(height: 42)
    }
    private func hint(_ title: String, _ keys: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12)).lineLimit(1)
                KeyCap(keys)
            }.foregroundStyle(DynoPalette.secondary).padding(.horizontal, 6).frame(height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).focusable(false).accessibilityLabel(title)
    }
}

/// The rows, and the detail of the selected one. Typing changes the search line at once; this view waits until there is something new to show.
private struct ResultsView: View, Equatable {
    let model: LauncherModel
    let revision: Int
    let selection: String?
    let scrollRequest: Int
    let showsNumbers: Bool
    let accent: DynoAccentTheme

    static func == (old: ResultsView, new: ResultsView) -> Bool { old.revision == new.revision && old.selection == new.selection && old.scrollRequest == new.scrollRequest && old.showsNumbers == new.showsNumbers && old.accent == new.accent }
    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    if let columns = model.source?.columns, columns > 1 { grid(columns) } else { list }
                }
                .onChange(of: scrollRequest) { _, _ in if let id = model.selection { proxy.scrollTo(anchor(for: id)) } }
            }
            if let detail = model.detail {
                Rectangle().fill(DynoPalette.hairline).frame(width: 1)
                LauncherDetailView(detail: detail, row: selection).frame(width: 340)
            }
        }
    }
    private var list: some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            ForEach(model.sections) { section in
                if !section.title.isEmpty { heading(section.title) }
                ForEach(section.rows(of: 1)) { row in if let item = row.items.first { listRow(item) } }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
    }
    private func listRow(_ item: LauncherItem) -> some View {
        let selected = item.id == model.selection
        return Button { model.choose(item.id) } label: { LauncherRow(item: item, selected: selected, number: model.number(of: item.id)) }
            .buttonStyle(RowButtonStyle()).focusable(false).onContinuousHover { if case .active = $0 { model.pointer(over: item.id) } }
            .accessibilityLabel([item.title, item.subtitle].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityValue(([item.kind] + item.marks).filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityHint(selected ? "Command-K shows all actions." : "")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func grid(_ columns: Int) -> some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(model.sections) { section in
                if !section.title.isEmpty { heading(section.title) }
                if section.isText {
                    ForEach(section.rows(of: columns)) { row in
                        SymbolRow(items: row.items, columns: columns, selection: row.items.firstIndex { $0.id == model.selection }, accent: accent, choose: model.choose) { model.pointer(over: $0) }.equatable()
                    }
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4) {
                        ForEach(section.items) { item in
                            Button { model.choose(item.id) } label: { LauncherTile(item: item, selected: item.id == model.selection) }
                                .buttonStyle(RowButtonStyle()).focusable(false).onHover { if $0 { model.pointer(over: item.id) } }
                                .help(item.title).accessibilityLabel(item.title).accessibilityAddTraits(item.id == model.selection ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
    /// The view to scroll to: the row, or the row of tiles the item is in.
    private func anchor(for id: String) -> String {
        guard let columns = model.source?.columns, let section = model.sections.first(where: { $0.items.contains { $0.id == id } }), columns == 1 || section.isText else { return id }
        return section.rows(of: columns).first { $0.items.contains { $0.id == id } }?.id ?? id
    }
    private func heading(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold, design: .rounded)).tracking(1.4).foregroundStyle(DynoPalette.secondary)
            .padding(.horizontal, 12).padding(.top, 9).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }
}

struct KeyCap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium, design: .rounded)).padding(.horizontal, 5).frame(minWidth: 20, minHeight: 18)
            .background(DynoPalette.elevated, in: RoundedRectangle(cornerRadius: 5, style: .continuous)).accessibilityHidden(true)
    }
}

struct LauncherIconView: View {
    @Environment(\.dynoAccent) private var accent
    let icon: LauncherIcon
    var size: CGFloat = 24
    var body: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name).font(.system(size: size * 0.54, weight: .medium)).foregroundStyle(accent.color).frame(width: size, height: size)
                .background(accent.color.opacity(0.11), in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
        case .file(let path): Image(nsImage: IconCache.shared.icon(for: path)).resizable().frame(width: size, height: size)
        case .image(let image): Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
        case .picture(let file): PictureView(file: file, pixels: 72).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
        case .text(let text): Text(text).font(.system(size: size * 0.8)).foregroundStyle(DynoPalette.ink).frame(width: size, height: size)
        case .color(let color): Circle().fill(color).overlay(Circle().strokeBorder(DynoPalette.ink.opacity(0.2))).frame(width: size * 0.8, height: size * 0.8).frame(width: size, height: size)
        }
    }
}

private struct SelectionBackground: ViewModifier {
    @Environment(\.dynoAccent) private var accent
    let selected: Bool
    func body(content: Content) -> some View {
        content
            .background(selected ? accent.color.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .leading) { if selected { Capsule().fill(accent.color).frame(width: 3, height: 16).padding(.leading, 3) } }
            .contentShape(Rectangle())
    }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.7 : 1) }
}

/// A new page comes in from the side it lies on. Only the drawing moves: keys, results and clicks do not wait for it.
private struct PageSlide: ViewModifier {
    let step: LauncherModel.Step
    let still: Bool
    func body(content: Content) -> some View {
        if still { content } else {
            content.keyframeAnimator(initialValue: CGFloat.zero, trigger: step.number) { view, shift in view.offset(x: shift) } keyframes: { _ in
                MoveKeyframe(CGFloat(step.direction) * 14)
                CubicKeyframe(0, duration: 0.16)
            }
        }
    }
}

private struct LauncherRow: View {
    let item: LauncherItem
    let selected: Bool
    let number: Int?
    var body: some View {
        Group { if let answer = item.answer { large(answer) } else { row } }
            .modifier(SelectionBackground(selected: selected))
    }
    private var row: some View {
        HStack(spacing: 10) {
            LauncherIconView(icon: item.icon)
            Text(item.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1).layoutPriority(1)
            if !item.subtitle.isEmpty { Text(item.subtitle).font(.system(size: 12.5)).foregroundStyle(DynoPalette.secondary).lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: 8)
            ForEach(item.marks, id: \.self) { KeyCap($0) }
            if let number { KeyCap("⌘\(number)") } else if !item.kind.isEmpty { Text(item.kind).font(.system(size: 12)).foregroundStyle(DynoPalette.secondary).fixedSize() }
        }
        .padding(.horizontal, 13).frame(height: 36)
    }
    private func large(_ answer: CalculatorAnswer) -> some View {
        HStack(spacing: 12) {
            Text(answer.question).font(.system(size: 15)).foregroundStyle(DynoPalette.secondary).lineLimit(1).truncationMode(.head)
            Text("=").font(.system(size: 15)).foregroundStyle(DynoPalette.secondary)
            Text(answer.result).font(.system(size: 27, weight: .light, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).layoutPriority(1)
            Spacer(minLength: 8)
            Text(answer.detail).font(.system(size: 11.5)).foregroundStyle(DynoPalette.secondary).multilineTextAlignment(.trailing).lineLimit(2)
        }
        .padding(.horizontal, 16).frame(height: 60)
    }
}

private struct LauncherTile: View {
    @Environment(\.dynoAccent) private var accent
    let item: LauncherItem
    let selected: Bool
    var body: some View {
        LauncherIconView(icon: item.icon, size: 36)
            .frame(maxWidth: .infinity).frame(height: 54)
            .background(selected ? accent.color.opacity(0.13) : DynoPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { if selected { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(accent.color, lineWidth: 1.5) } }
            .contentShape(Rectangle())
    }
}

extension LauncherSection {
    /// Only characters, which can be drawn a row at a time.
    var isText: Bool { items.allSatisfy { if case .text = $0.icon { return true }; return false } }
    struct Row: Identifiable { var id: String; var items: ArraySlice<LauncherItem> }
    func rows(of columns: Int) -> [Row] {
        stride(from: 0, to: items.count, by: columns).map { start in Row(id: "\(id):\(start)", items: items[start..<min(items.count, start + columns)]) }
    }
}

/// One row of emoji tiles in a single drawing. Eighty views of their own would take several frames to build.
private struct SymbolRow: View, Equatable {
    let items: ArraySlice<LauncherItem>
    let columns: Int
    let selection: Int?
    let accent: DynoAccentTheme
    let choose: (String) -> Void
    let hover: (String) -> Void
    private let gap: CGFloat = 4

    static func == (old: SymbolRow, new: SymbolRow) -> Bool {
        old.selection == new.selection && old.columns == new.columns && old.accent == new.accent && old.items.elementsEqual(new.items) { $0.id == $1.id }
    }
    private func tile(_ position: Int, _ width: CGFloat) -> CGRect {
        let side = (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        return CGRect(x: (side + gap) * CGFloat(position), y: 0, width: side, height: 54)
    }
    private func item(at x: CGFloat, _ width: CGFloat) -> String? {
        let index = items.startIndex + Int(x / ((width + gap) / CGFloat(columns)))
        return x >= 0 && items.indices.contains(index) ? items[index].id : nil
    }
    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                for (position, index) in items.indices.enumerated() {
                    let area = tile(position, size.width), shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                    context.fill(shape.path(in: area), with: .color(index == selection ? accent.color.opacity(0.13) : DynoPalette.surface))
                    if index == selection { context.stroke(shape.path(in: area.insetBy(dx: 0.75, dy: 0.75)), with: .color(accent.color), lineWidth: 1.5) }
                    if case .text(let text) = items[index].icon { context.draw(Text(text).font(.system(size: 28.8)).foregroundStyle(DynoPalette.ink), at: CGPoint(x: area.midX, y: area.midY)) }
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { if let id = item(at: $0.location.x, geometry.size.width) { choose(id) } })
            .onContinuousHover { phase in if case .active(let place) = phase, let id = item(at: place.x, geometry.size.width) { hover(id) } }
            .accessibilityChildren {
                HStack { ForEach(items) { item in Button(item.title) { choose(item.id) }.accessibilityAddTraits(item.id == selection.map { items[$0].id } ? .isSelected : []) } }
            }
        }.frame(height: 54)
    }
}

struct LauncherDetailView: View {
    let detail: LauncherDetail
    let row: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch detail.content {
                case .text(let text): LongText(text: text, font: .systemFont(ofSize: 13))
                case .code(let text): LongText(text: text, font: .monospacedSystemFont(ofSize: 12, weight: .regular))
                case .markdown(let text): scroll { MarkdownText(text) }.id(row) // Starts at its top for every row.
                case .image(let image): Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).padding(14)
                case .picture(let file): PictureView(file: file, pixels: 1000).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).padding(14)
                case .file(let url): FilePreview(url: url).padding(14)
                case .none: Color.clear
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if !detail.facts.isEmpty {
                Rectangle().fill(DynoPalette.hairline).frame(height: 1)
                VStack(spacing: 6) {
                    ForEach(detail.facts, id: \.0) { fact in
                        HStack(alignment: .firstTextBaseline) {
                            Text(fact.0).foregroundStyle(DynoPalette.secondary)
                            Spacer(minLength: 12)
                            Text(fact.1).lineLimit(2).multilineTextAlignment(.trailing).truncationMode(.middle)
                        }.accessibilityElement(children: .combine)
                    }
                }.font(.system(size: 12)).padding(14)
            }
        }
    }
    private func scroll(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView { content().frame(maxWidth: .infinity, alignment: .leading).padding(14) }
    }
}

/// Text of any length. AppKit lays out only the part that can be seen; SwiftUI would lay out all of it for every row on the way.
private struct LongText: NSViewRepresentable {
    let text: String
    let font: NSFont
    func makeNSView(context: Context) -> NSScrollView {
        let view = NSTextView()
        view.isEditable = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 9, height: 14)
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.textContainer?.widthTracksTextView = true
        view.layoutManager?.allowsNonContiguousLayout = true
        view.setAccessibilityLabel("Content")
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = view
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, view.string != text || view.font != font else { return }
        view.string = text
        view.font = font
        view.textColor = .labelColor
        view.scroll(.zero)
    }
}

struct LauncherEmptyView: View {
    @Environment(\.dynoAccent) private var accent
    let empty: LauncherEmpty
    var loading = false
    let action: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            if loading { ProgressView().controlSize(.small).frame(height: 34) }
            else { Image(systemName: empty.symbol).font(.system(size: 28, weight: .light)).foregroundStyle(accent.color).frame(height: 34) }
            Text(empty.title).font(.system(size: 16, weight: .semibold, design: .rounded))
            Text(empty.detail).font(.system(size: 13)).foregroundStyle(DynoPalette.secondary).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: 440)
            if let button = empty.action {
                Button(action: action) { HStack(spacing: 8) { Text(button.title); Text("↩").opacity(0.7) } }.buttonStyle(DynoPrimaryButtonStyle()).focusable(false).padding(.top, 6)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(24)
    }
}

private struct ActionDrawer: View {
    @Environment(\.dynoGlass) private var glass
    @ObservedObject var model: LauncherModel
    @Environment(\.dynoAccent) private var accent
    var body: some View {
        if let drawer = model.drawer {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Capsule().fill(accent.color).frame(width: 3, height: 13).accessibilityHidden(true)
                    Text(drawer.filter.isEmpty ? model.selectedItem?.title ?? "Actions" : drawer.filter).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text(drawer.filter.isEmpty ? "Type to filter" : "⌫").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary)
                }.padding(.horizontal, 16).frame(height: 46)
                Rectangle().fill(DynoPalette.hairline).frame(height: 1)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 1) {
                            ForEach(Array(drawer.visible.enumerated()), id: \.element.id) { index, action in
                                Button { model.perform(action, for: model.selectedItem) } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: action.symbol).font(.system(size: 12, weight: .medium)).frame(width: 18).foregroundStyle(accent.color)
                                        Text(action.title).font(.system(size: 13)).lineLimit(1)
                                        Spacer(minLength: 6)
                                        if let shortcut = action.shortcut { KeyCap(shortcut.text) } else if index == 0, drawer.filter.isEmpty { KeyCap("↩") } else if index == 1, drawer.filter.isEmpty { KeyCap("⌘↩") }
                                    }
                                    .padding(.horizontal, 12).frame(height: 34)
                                    .modifier(SelectionBackground(selected: index == drawer.selection))
                                }
                                .buttonStyle(RowButtonStyle()).focusable(false).onHover { if $0 { model.pointer(overAction: index) } }
                                .accessibilityLabel(action.title).accessibilityAddTraits(index == drawer.selection ? .isSelected : [])
                            }
                            if drawer.visible.isEmpty { Text("No action matches.").foregroundStyle(DynoPalette.secondary).padding(20) }
                        }.padding(8)
                    }
                    .onChange(of: drawer.selection) { _, new in if drawer.visible.indices.contains(new) { proxy.scrollTo(drawer.visible[new].id) } }
                }
            }
            .frame(width: 300).frame(maxHeight: .infinity)
            .background(glass == nil ? .clear : DynoPalette.elevated).background(DynoPalette.canvas).background(.black)
            .overlay(alignment: .leading) { Rectangle().fill(DynoPalette.ink.opacity(0.13)).frame(width: 1) }
            .compositingGroup().shadow(color: .black.opacity(0.14), radius: 12, x: -2)
            .accessibilityElement(children: .contain).accessibilityLabel("Actions")
        }
    }
}

private struct ConfirmationCard: View {
    let action: LauncherAction
    @ObservedObject var model: LauncherModel
    var body: some View {
        ZStack {
            DynoPalette.canvas.opacity(0.72).onTapGesture { model.cancelConfirmation() }
            if let confirmation = action.confirmation {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if confirmation.destructive { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DynoPalette.critical).accessibilityHidden(true) }
                        Text(confirmation.title)
                    }.font(.system(size: 16, weight: .semibold))
                    Text(confirmation.detail).foregroundStyle(DynoPalette.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Spacer()
                        Button { model.cancelConfirmation() } label: { HStack { Text("Cancel"); KeyCap("esc") } }.buttonStyle(.plain).focusable(false)
                        Button { model.confirm() } label: { HStack { Text(confirmation.button); Text("⌘↩").opacity(0.75) } }.buttonStyle(DynoPrimaryButtonStyle(destructive: confirmation.destructive)).focusable(false)
                    }.padding(.top, 8)
                }
                .padding(20).frame(width: 400)
                .background(DynoPalette.elevated).background(DynoPalette.canvas).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(DynoPalette.ink.opacity(0.13)))
                .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            }
        }
    }
}

/// The search field is an AppKit field: it takes the keyboard at once and works with every input method.
private struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    let model: LauncherModel

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 20, weight: .regular)
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search Dyno")
        return field
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text; field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0) }
        let ink = context.environment.dynoGlass == nil ? DynoPalette.secondaryInk.solid : DynoPalette.secondaryInk.glass
        if context.coordinator.prompt != prompt || context.coordinator.ink != ink {
            context.coordinator.prompt = prompt
            context.coordinator.ink = ink
            field.placeholderAttributedString = NSAttributedString(string: prompt, attributes: [.foregroundColor: ink, .font: NSFont.systemFont(ofSize: 20, weight: .light)])
        }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchField
        var prompt = ""
        var ink: NSColor?
        init(_ parent: SearchField) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) { if let field = notification.object as? NSTextField { parent.text = field.stringValue } }
    }
    /// Takes the keyboard whenever it appears and whenever its window becomes key.
    private final class FocusingField: NSTextField {
        private var observer: NSObjectProtocol?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in self?.focus() }
            focus()
        }
        private func focus() {
            guard let window, currentEditor() == nil else { return }
            window.makeFirstResponder(self)
            // Go on typing at the end instead of replacing everything.
            currentEditor()?.selectedRange = NSRange(location: (stringValue as NSString).length, length: 0)
        }
        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
