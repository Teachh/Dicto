import AppKit
import KeyboardShortcuts
import SwiftUI

enum AppState: Equatable {
    case idle
    case downloadingModel
    case recording
    case transcribing
    case error(String)
}

extension KeyboardShortcuts.Name {
    /// Option + Space by default (avoids ⌘H, which macOS reserves for "Hide").
    nonisolated(unsafe) static let toggleDictation = Self("toggleDictation", default: .init(.space, modifiers: [.option]))
}

/// State machine tying together hotkey → audio → WhisperKit → vocabulary post-processing → paste.
@MainActor
final class AppController: ObservableObject {
    static let shared = AppController()

    @Published private(set) var state: AppState = .idle { didSet { stateDidChange() } }
    /// Short transient message shown in the HUD (e.g. "Recording too short").
    @Published private(set) var notice: String? { didSet { updateHUD() } }
    @Published private(set) var isModelReady = false
    /// 0...1 while downloading; `nil` while the model is being loaded (indeterminate).
    @Published private(set) var modelProgress: Double?
    @Published private(set) var lastTranscription: String?
    @Published private(set) var audioLevel: Float = 0

    let vocabulary = VocabularyStore()
    let permissions = PermissionsModel()

    private let recorder = AudioRecorder()
    private let transcriber = TranscriptionService()
    private lazy var hud = FloatingHUD(controller: self)

    private var started = false
    private var preparation: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var errorResetTask: Task<Void, Never>?

    /// 0.4 s at 16 kHz. Shorter clips are accidental key presses.
    private static let minimumSamples = 6_400

    private init() {}

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        KeyboardShortcuts.onKeyDown(for: .toggleDictation) { [weak self] in
            Task { @MainActor [weak self] in self?.toggle() }
        }
        recorder.onLevel = { [weak self] level in
            Task { @MainActor [weak self] in self?.audioLevel = level }
        }
        if !PermissionsModel.isAccessibilityTrusted { permissions.promptAccessibility() }
        prepareModel()
    }

    // MARK: - Hotkey

    func toggle() {
        switch state {
        case .idle:
            guard isModelReady else {
                prepareModel()
                return
            }
            Task { await startRecording() }
        case .recording:
            stopAndTranscribe()
        case .downloadingModel:
            showNotice(statusLine)
        case .transcribing:
            break
        case .error:
            // A new key press dismisses the error and retries from idle.
            errorResetTask?.cancel()
            state = .idle
            toggle()
        }
    }

    func copyLastTranscription() {
        guard let lastTranscription else { return }
        PasteService.copy(lastTranscription)
    }

    // MARK: - Presentation helpers

    var statusLine: String {
        switch state {
        case .idle: isModelReady ? "Ready" : "Model not loaded: press the shortcut to retry"
        case .downloadingModel:
            if let modelProgress { "Downloading model… \(Int(modelProgress * 100))%" } else { "Loading model…" }
        case .recording: "Recording…"
        case .transcribing: "Transcribing…"
        case .error(let message): "Error: \(message)"
        }
    }

    /// SF Symbol for non-idle states; `nil` means the custom Dicto logo is shown (idle).
    var menuBarSymbol: String? {
        switch state {
        case .idle: nil
        case .downloadingModel: "arrow.down.circle"
        case .recording: "record.circle.fill"
        case .transcribing: "text.bubble"
        case .error: "exclamationmark.triangle"
        }
    }

    // MARK: - Model

    private func prepareModel() {
        guard preparation == nil, !isModelReady else { return }
        state = .downloadingModel
        modelProgress = nil

        preparation = Task { [weak self] in
            guard let self else { return }
            do {
                try await transcriber.prepare { [weak self] phase in
                    Task { @MainActor [weak self] in self?.handle(phase) }
                }
                isModelReady = true
                if state == .downloadingModel { state = .idle }
            } catch {
                fail("Could not prepare the model: \(error.localizedDescription)")
            }
            preparation = nil
        }
    }

    private func handle(_ phase: ModelPreparationPhase) {
        guard state == .downloadingModel else { return }
        switch phase {
        case .downloading(let fraction): modelProgress = fraction
        case .loading: modelProgress = nil
        }
    }

    // MARK: - Recording → transcription → paste

    private func startRecording() async {
        guard await permissions.ensureMicrophoneAccess() else {
            fail("Microphone access denied. Grant it in Settings › General.")
            return
        }
        // The state may have changed while the system permission prompt was up.
        guard state == .idle else { return }
        do {
            try recorder.start()
            state = .recording
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func stopAndTranscribe() {
        let samples = recorder.stop()
        guard samples.count >= Self.minimumSamples else {
            state = .idle
            showNotice("Recording too short")
            return
        }

        state = .transcribing
        let terms = vocabulary.promptTerms
        let language = DictationLanguage.current

        Task {
            do {
                let raw = try await transcriber.transcribe(audio: samples, language: language, vocabularyTerms: terms)
                // Layer 2 of custom-vocabulary accuracy: replace known mis-transcriptions.
                let text = vocabulary.postProcess(raw)
                guard !text.isEmpty else {
                    state = .idle
                    showNotice("No speech detected")
                    return
                }
                lastTranscription = text
                try await PasteService.paste(text)
                state = .idle
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    // MARK: - Errors, notices, HUD

    private func fail(_ message: String) {
        state = .error(message)
        errorResetTask?.cancel()
        errorResetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, case .error = state else { return }
            state = .idle
        }
    }

    private func showNotice(_ text: String) {
        noticeTask?.cancel()
        notice = text
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    private func stateDidChange() {
        if state != .recording { audioLevel = 0 }
        updateHUD()
    }

    private func updateHUD() {
        switch state {
        case .recording, .transcribing, .error:
            hud.show()
        case .idle, .downloadingModel:
            if notice != nil { hud.show() } else { hud.hide() }
        }
    }
}
