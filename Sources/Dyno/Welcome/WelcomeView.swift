import AppKit
import DynoCore
import SwiftUI

/// The first start: a picture and a word of welcome, the terms, and what to know. Every update shows the picture once with what is new, and the terms if they have changed.
struct WelcomeView: View {
    enum Step: Equatable { case hello, install, terms, ready }
    /// Why it is there: the first start, an update with or without new terms, or someone who wants to see it again.
    enum Occasion {
        case first, newTerms, updated, again
        /// What a start of Dyno calls for.
        static func due(_ preferences: Preferences, _ metadata: ReleaseMetadata) -> Occasion? {
            if !preferences.onboardingComplete { return .first }
            if metadata.requiresAcceptance(savedVersion: preferences.acceptedLegalVersion) { return .newTerms }
            return metadata.isUpdate(lastRelease: preferences.lastRelease) ? .updated : nil
        }
    }
    static let runningFromDiskImage = Bundle.main.bundleURL.path.hasPrefix("/Volumes/")
    let launcher: LauncherServices
    let occasion: Occasion
    let close: () -> Void
    @EnvironmentObject private var store: DynoStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State var step = Step.hello
    @State private var shown = false
    @State private var agreed = false
    @State private var document = LegalDocument.terms

    private var returning: Bool { occasion == .newTerms || occasion == .updated }
    private var metadata: ReleaseMetadata { LegalDocuments.configuration }
    private var reduceMotion: Bool { systemReduceMotion || store.state.preferences.reduceMotion }
    private var runningFromDiskImage: Bool { Self.runningFromDiskImage }
    private var news: String { (["New in \(metadata.shortVersion):"] + metadata.whatsNew.lines + (occasion == .newTerms ? ["The terms are new too."] : [])).joined(separator: "\n") }
    private static let cream = Color(.sRGB, red: 1, green: 0.95, blue: 0.86, opacity: 1), night = Color(.sRGB, red: 0.09, green: 0.05, blue: 0.14, opacity: 1)

    var body: some View {
        ZStack(alignment: .topLeading) {
            WelcomeScene(moves: !reduceMotion)
            Group {
                switch step {
                case .hello: hello
                case .install: install
                case .terms: terms
                case .ready: ready
                }
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)))
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 26, height: 26).background(.black.opacity(0.28), in: Circle()).contentShape(Circle()) }
                .buttonStyle(DynoPlainButtonStyle(radius: 13, outset: 2)).foregroundStyle(Self.cream.opacity(0.85)).padding(16).frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel("Close")
        }
        .frame(width: WelcomeScene.size.width, height: WelcomeScene.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.14)) }
        .foregroundStyle(Self.cream)
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
        .environment(\.dynoAccent, DynoAccentTheme(selection: .hotRed, scheme: .dark))
        .environment(\.dynoReducesMotion, reduceMotion)
        .onAppear {
            withAnimation(reduceMotion ? nil : .smooth(duration: 1.1).delay(1.1)) { shown = true }
        }
    }

    private func go(_ next: Step) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { step = next } }

    // MARK: Hello

    private var hello: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            VStack(alignment: .leading, spacing: returning ? -14 : -24) {
                ForEach(returning ? ["Dyno has", "grown."] : ["Meet", "Dyno."], id: \.self) { Text($0).padding(.trailing, 6) }
            }
            .font(.system(size: returning ? 72 : 100, weight: .heavy, design: .rounded)).tracking(-3).fixedSize().accessibilityElement(children: .combine)
            Text(returning ? news : "An island at the top of your Mac.\nEverything else, one keystroke away.")
                .font(.system(size: 18, weight: .medium, design: .rounded)).lineSpacing(4).foregroundStyle(Self.cream.opacity(0.86)).padding(.top, 14)
            Button(returning ? "Continue" : "Get started") {
                if occasion == .again { go(.ready) } else if metadata.publicRelease && runningFromDiskImage { go(.install) } else if occasion == .updated { close() } else { go(.terms) }
            }
                .buttonStyle(WelcomeButtonStyle()).keyboardShortcut(.defaultAction).padding(.top, 30)
        }
        .padding(.leading, 54).padding(.bottom, 58)
        .opacity(shown || reduceMotion ? 1 : 0).offset(y: shown || reduceMotion ? 0 : 22)
    }

    private var install: some View {
        card(title: "First, a home for Dyno", detail: "Dyno is still running from the installer.") {
            Text("Drag Dyno onto the Applications folder in the installer window, eject the installer, then open Dyno from Applications.").font(.system(size: 14)).lineSpacing(4)
            Spacer()
            HStack { Button("Open Applications") { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications")) }.buttonStyle(DynoButtonStyle()); Spacer(); Button("Quit Dyno") { NSApp.terminate(nil) }.buttonStyle(WelcomeButtonStyle()).keyboardShortcut(.defaultAction) }
        }
    }

    // MARK: Terms

    private var terms: some View {
        card(title: returning ? "New terms" : "The fine print", detail: "No account and no tracking. Your notes, clipboard and files stay on this Mac unless you send them somewhere.") {
            HStack(spacing: 6) {
                ForEach(LegalDocument.allCases) { item in
                    Button(item.shortTitle) { document = item }
                        .buttonStyle(DynoPlainButtonStyle(radius: 9, outset: 0))
                        .font(.system(size: 12, weight: .semibold)).padding(.horizontal, 11).frame(height: 28)
                        .foregroundStyle(document == item ? Self.night : Self.cream.opacity(0.8))
                        .background(document == item ? Self.cream : .white.opacity(0.08), in: Capsule())
                        .accessibilityAddTraits(document == item ? .isSelected : [])
                }
            }
            LegalText(document: document, size: 12).padding(14)
                .background(.black.opacity(0.34), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.1)) }
            if metadata.publicRelease {
                Toggle("I agree to the Terms of Use & EULA and acknowledge the Privacy Notice.", isOn: $agreed).toggleStyle(DynoCheckStyle()).font(.system(size: 12.5, weight: .medium))
            } else {
                Text("Development preview. This is not a public release.").font(.system(size: 12)).opacity(0.8)
            }
            HStack {
                Button("Back") { go(.hello) }.buttonStyle(DynoButtonStyle())
                Spacer()
                Button(metadata.publicRelease ? "Agree and continue" : "Continue", action: accept)
                    .buttonStyle(WelcomeButtonStyle()).keyboardShortcut(.defaultAction)
                    .disabled(metadata.publicRelease && (!agreed || !metadata.legalReviewApproved || runningFromDiskImage))
            }
        }
    }
    private func accept() {
        if metadata.publicRelease {
            store.state.preferences.acceptedLegalVersion = metadata.legalVersion
            store.state.preferences.legalAcceptedAt = Date()
            store.state.preferences.lastRelease = metadata.release
        }
        store.state.preferences.onboardingComplete = true
        store.changed()
        NotificationCenter.default.post(name: .dynoSetupFinished, object: nil)
        go(.ready)
    }

    // MARK: Ready

    private var replacesSpotlight: Binding<Bool> { Binding(get: { store.state.preferences.launcher.replacesSpotlight }, set: { launcher.preferences.replacesSpotlight = $0 }) }

    private var ready: some View {
        card(title: "You’re all set", detail: "Three things to remember.") {
            tip(launcher.activeShortcut?.symbols ?? LauncherPreferences.defaultShortcut.symbols, "Open the launcher", "Apps, files, sums, clipboard, snippets and commands.")
            tip(["⌃", "⌥", "D"], "Show the island", "Or move the pointer to the top of the screen and click.")
            tip(["Esc"], "Close either one", "Everything else is in Settings, on the island’s last tab.")
            if launcher.spotlight != nil {
                VStack(alignment: .leading, spacing: 6) {
                    SettingSwitch("Use ⌘Space for Dyno instead of Spotlight", isOn: replacesSpotlight).font(.system(size: 13, weight: .medium))
                    Text("Spotlight gets it back whenever Dyno is not running. You can change this in Settings.").font(.system(size: 12)).foregroundStyle(Self.cream.opacity(0.72)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Spacer(minLength: 0)
            HStack { Spacer(); Button("Start using Dyno", action: close).buttonStyle(WelcomeButtonStyle()).keyboardShortcut(.defaultAction) }
        }
    }
    private func tip(_ keys: [String], _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    Text(key).font(.system(size: 13, weight: .semibold, design: .rounded)).padding(.horizontal, 8).frame(minWidth: 28).frame(height: 28)
                        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.18)) }
                }
            }.frame(width: 112, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold, design: .rounded))
                Text(detail).font(.system(size: 12)).foregroundStyle(Self.cream.opacity(0.72)).fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }

    private func card<Content: View>(title: String, detail: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 34, weight: .heavy, design: .rounded)).tracking(-0.8).accessibilityAddTraits(.isHeader)
                Text(detail).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Self.cream.opacity(0.78)).fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(26).frame(width: 468, height: 520, alignment: .topLeading)
        .background(Self.night.opacity(0.9), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.13)) }
        .shadow(color: .black.opacity(0.35), radius: 26, y: 12)
        .padding(.leading, 40).padding(.top, 40)
    }
}

private struct WelcomeButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Button(configuration).buttonStyle(Look()).dynoFocusCue(radius: 22, outset: 4) }
    private struct Look: ButtonStyle {
        @Environment(\.isEnabled) private var enabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.system(size: 15, weight: .bold, design: .rounded)).lineLimit(1).padding(.horizontal, 24).frame(height: 44)
                .foregroundStyle(Color(.sRGB, red: 0.17, green: 0.07, blue: 0.17, opacity: enabled ? 1 : 0.6))
                .background(Color(.sRGB, red: 1, green: 0.93, blue: 0.81, opacity: enabled ? 1 : 0.4), in: Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : 1).contentShape(Capsule())
        }
    }
}

/// What the island shows until the welcome window has done its part.
struct SetupPrompt: View {
    var body: some View {
        VStack(spacing: 14) {
            DynoLogoView().frame(width: 96, height: 96)
            Text("Dyno is almost ready").font(.system(size: 23, weight: .semibold, design: .rounded))
            Text("Finish the welcome to use the island and the launcher.").foregroundStyle(DynoPalette.secondary)
            Button("Continue") { NotificationCenter.default.post(name: .dynoShowWelcome, object: nil) }.buttonStyle(DynoPrimaryButtonStyle())
        }
        .multilineTextAlignment(.center).padding(24).padding(.top, 60).frame(maxWidth: .infinity)
    }
}
