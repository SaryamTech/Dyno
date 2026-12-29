import AppKit
import DynoCore
import SwiftUI

/// The latest copies, one click away. The full history with search is in the launcher.
struct ClipboardView: View {
    @Environment(\.dynoAccent) private var accent
    @EnvironmentObject private var store: DynoStore
    @ObservedObject var history: ClipboardHistory
    let services: LauncherServices
    private var preferences: LauncherPreferences { store.state.preferences.launcher }
    private var entries: [ClipboardEntry] {
        let all = history.timeline.entries
        return Array((all.filter(\.pinned) + all.filter { !$0.pinned }).prefix(8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if preferences.clipboardEnabled, !history.isBlockedByMacOS {
                    Text(preferences.clipboardPaused ? "Paused. Nothing new is recorded." : "Your latest copies, on this Mac only").font(.system(size: 13)).foregroundStyle(DynoPalette.secondary)
                }
                Spacer()
                if preferences.clipboardEnabled {
                    IconButton(symbol: preferences.clipboardPaused ? "play.fill" : "pause.fill", label: preferences.clipboardPaused ? "Resume recording" : "Pause recording") { services.preferences.clipboardPaused.toggle() }
                    Button("Show all") { services.controller.show(.clipboard) }.buttonStyle(DynoPrimaryButtonStyle())
                }
            }
            if !preferences.clipboardEnabled {
                DynoCard {
                    EmptyFeature(symbol: "doc.on.clipboard", title: "Find what you copied again", detail: "Dyno keeps text, links, pictures and files you copy, on this Mac only. Password managers and items marked as secret are skipped. You can pause or clear it at any time.")
                    Button("Turn on clipboard history") { services.preferences.clipboardEnabled = true }.buttonStyle(DynoPrimaryButtonStyle()).frame(maxWidth: .infinity)
                }
            } else if history.isBlockedByMacOS {
                DynoCard { EmptyFeature(symbol: "hand.raised", title: "macOS keeps the clipboard from Dyno", detail: "Allow Dyno under Privacy & Security → Paste from Other Apps.") }
            } else if entries.isEmpty {
                DynoCard { EmptyFeature(symbol: "doc.on.clipboard", title: preferences.clipboardPaused ? "Paused" : "Nothing copied yet", detail: preferences.clipboardPaused ? "Nothing you copy is recorded." : "Copy something, and it appears here.") }
            } else {
                VStack(spacing: 6) { ForEach(entries) { row($0) } }
            }
        }
    }

    private func row(_ entry: ClipboardEntry) -> some View {
        Button { copy(entry) } label: {
            HStack(spacing: 11) {
                LauncherIconView(icon: ClipboardSource.icon(entry, history), size: 20).frame(width: 24)
                Text(entry.label).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if entry.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(accent.color).accessibilityLabel("Pinned") }
                Text(entry.source?.name ?? "").font(.system(size: 11)).foregroundStyle(DynoPalette.secondary).lineLimit(1)
                Text(Calendar.current.isDateInToday(entry.copiedAt) ? entry.copiedAt.formatted(date: .omitted, time: .shortened) : entry.copiedAt.formatted(.dateTime.day().month(.abbreviated))).font(.system(size: 11)).monospacedDigit().foregroundStyle(DynoPalette.secondary)
            }
            .padding(.horizontal, 12).frame(height: 36)
            .dynoSurface(radius: 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(DynoPlainButtonStyle(radius: 11, outset: 2)).help("Copy again")
        .contextMenu {
            Button("Copy") { copy(entry) }
            Button(entry.pinned ? "Unpin" : "Pin") { history.togglePin(entry.id) }
            Button("Delete") { history.remove(entry.id) }
        }
    }
    private func copy(_ entry: ClipboardEntry) {
        do { try history.copy(entry); store.showToast("Copied.") } catch { store.showToast(error.localizedDescription) }
    }
}
