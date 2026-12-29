import AVFoundation
import DynoCore
import Speech
import SwiftUI

/// Speech to text with the on-device model only. Audio is never stored and never leaves this Mac.
@MainActor final class Dictation: ObservableObject {
    enum State: Equatable { case starting, listening, finished, failed(String) }
    @Published private(set) var state = State.starting
    @Published private(set) var text = ""
    @Published private(set) var level = 0.0
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var finished = ""

    static let languages: [(title: String, value: String)] = {
        let locales = SFSpeechRecognizer.supportedLocales().filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }
        return [("Language of this Mac", "")] + locales.map { (Locale.current.localizedString(forIdentifier: $0.identifier) ?? $0.identifier, $0.identifier) }.sorted { $0.0 < $1.0 }
    }()
    static var hasAsked: Bool { AVCaptureDevice.authorizationStatus(for: .audio) != .notDetermined && SFSpeechRecognizer.authorizationStatus() != .notDetermined }

    func start(language: String) async {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { state = .failed("Allow Dyno under Privacy & Security → Microphone, then try again."); return }
        let allowed = await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { @Sendable status in done.resume(returning: status == .authorized) } }
        guard allowed else { state = .failed("Allow Dyno under Privacy & Security → Speech Recognition, then try again."); return }
        guard let recognizer = language.isEmpty ? SFSpeechRecognizer() : SFSpeechRecognizer(locale: Locale(identifier: language)), recognizer.supportsOnDeviceRecognition else {
            // No silent fallback to Apple's servers.
            state = .failed("macOS has no on-device model for this language. Choose another one in Launcher settings, or add it under Keyboard → Dictation.")
            return
        }
        guard state == .starting else { return }
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { state = .failed("No microphone is connected."); return }
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable [weak self] buffer, _ in
            let loudness = Self.loudness(buffer)
            Task { @MainActor in guard let self else { return }; self.request?.append(buffer); self.level = self.level * 0.6 + loudness * 0.4 }
        }
        listen(recognizer)
        do { engine.prepare(); try engine.start(); state = .listening } catch { stopEngine(); state = .failed("The microphone could not be started: \(error.localizedDescription)") }
    }
    private func listen(_ recognizer: SFSpeechRecognizer) {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.request = request
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            Task { @MainActor in
                guard let self, self.request === request else { return }
                if let result { self.text = Self.joined(self.finished, result.bestTranscription.formattedString) }
                guard result?.isFinal == true || error != nil else { return }
                self.finished = self.text
                // A long pause ends one recognition. Keep listening until the user stops.
                if self.state == .listening { self.listen(recognizer) }
            }
        }
    }
    private static func joined(_ first: String, _ second: String) -> String { first.isEmpty ? second : second.isEmpty ? first : first + " " + second }
    nonisolated private static func loudness(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        return min(1, Double((sum / Float(buffer.frameLength)).squareRoot()) * 8)
    }
    private func stopEngine() { if engine.isRunning { engine.stop() }; engine.inputNode.removeTap(onBus: 0) }
    /// Waits a moment for the last words before returning the text.
    func finish() async -> String {
        guard state == .listening else { return text }
        state = .finished
        stopEngine()
        request?.endAudio()
        try? await Task.sleep(for: .milliseconds(500))
        cancel()
        return text
    }
    func cancel() {
        if state == .listening { stopEngine() }
        if state != .finished, case .failed = state {} else { state = .finished }
        task?.cancel()
        task = nil
        request = nil
    }
}

struct DictationPage: View {
    @ObservedObject var dictation: Dictation
    let services: LauncherServices
    @Environment(\.dynoAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || services.store.state.preferences.reduceMotion }

    @MainActor static func open(_ services: LauncherServices) {
        let dictation = Dictation()
        services.model.push("Dictate", closed: { dictation.cancel() }, hidden: { dictation.cancel() }, view: DictationPage(dictation: dictation, services: services))
        Task {
            let language = services.preferences.dictationLanguage
            // The questions of macOS take the keyboard away; the page has to stay open meanwhile.
            if Dictation.hasAsked { await dictation.start(language: language) } else { await services.controller.whileHeldOpen { await dictation.start(language: language) } }
        }
    }
    private var prompt: String {
        switch dictation.state {
        case .listening: return "Speak now."
        case .finished: return "Nothing was heard. Go back and open Dictate to try again."
        case .starting, .failed: return "Starting the microphone."
        }
    }
    var body: some View {
        if case .failed(let reason) = dictation.state { LauncherEmptyView(empty: LauncherEmpty(symbol: "mic.slash", title: "Dictation cannot start", detail: reason)) {} }
        else {
            VStack(spacing: 0) {
                ScrollView {
                    Text(dictation.text.isEmpty ? prompt : dictation.text)
                        .font(.system(size: 19, weight: .light, design: .rounded)).lineSpacing(5).foregroundStyle(dictation.text.isEmpty ? DynoPalette.secondary : DynoPalette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(24).textSelection(.enabled)
                }
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(accent.color.opacity(0.16)).frame(width: 26, height: 26).scaleEffect(reduceMotion ? 1 : 1 + dictation.level * 0.5).opacity(reduceMotion ? 0.6 + dictation.level * 0.4 : 1)
                        Image(systemName: "mic.fill").font(.system(size: 12)).foregroundStyle(accent.color)
                    }.accessibilityHidden(true)
                    Text("Recognised on this Mac").foregroundStyle(DynoPalette.secondary)
                    Spacer()
                    Group {
                        Button("Copy") { finish(paste: false) }.keyboardShortcut("c", modifiers: [.command, .shift])
                        Button { finish(paste: true) } label: { HStack { Text("Paste"); Text("↩").opacity(0.7) } }.buttonStyle(DynoPrimaryButtonStyle()).keyboardShortcut(.return, modifiers: [])
                    }.disabled(dictation.text.isEmpty)
                }.padding(.horizontal, 24).padding(.vertical, 12)
            }
        }
    }
    private func finish(paste: Bool) {
        Task {
            let text = await dictation.finish()
            services.model.hide()
            guard !text.isEmpty else { return }
            do { if paste { try await services.output.paste(text) } else { services.output.copy(text); services.model.report("Copied.") } } catch { services.model.report(error.localizedDescription) }
        }
    }
}
