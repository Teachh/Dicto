import Foundation
@preconcurrency import WhisperKit

// MARK: - Shared support types

enum AppPaths {
    /// `~/Library/Application Support/Dicto`
    static let supportDirectory: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Dicto", isDirectory: true)

    /// Whisper models and tokenizer cache live here, so uninstalling (cask `zap`) removes them too.
    static var modelsDirectory: URL { supportDirectory.appendingPathComponent("Models", isDirectory: true) }
}

enum DictationLanguage: String, CaseIterable, Identifiable {
    case auto, es, en

    static let storageKey = "dictationLanguage"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: "Auto-detect (Spanish / English)"
        case .es: "Spanish"
        case .en: "English"
        }
    }

    /// `nil` lets Whisper detect the language for every utterance.
    var whisperCode: String? { self == .auto ? nil : rawValue }

    static var current: DictationLanguage {
        UserDefaults.standard.string(forKey: storageKey).flatMap(DictationLanguage.init(rawValue:)) ?? .auto
    }
}

enum ModelPreparationPhase: Sendable {
    case downloading(Double)
    case loading
}

// MARK: - Service

/// Wraps WhisperKit: model download/load and transcription with vocabulary-biased decoding.
actor TranscriptionService {
    static let modelVariant = "openai_whisper-large-v3_turbo"
    /// Whisper's prompt window is ~223 tokens; stay well under it.
    static let maxPromptTokens = 200

    enum ServiceError: LocalizedError {
        case modelNotReady

        var errorDescription: String? {
            switch self {
            case .modelNotReady: "The transcription model is not loaded yet."
            }
        }
    }

    private var whisper: WhisperKit?
    private var preparation: Task<Void, Error>?

    /// Downloads (first run only) and loads the model. Concurrent callers share one in-flight preparation.
    func prepare(onPhase: @escaping @Sendable (ModelPreparationPhase) -> Void) async throws {
        if whisper != nil { return }
        if let preparation { return try await preparation.value }

        let task = Task { try await loadModel(onPhase: onPhase) }
        preparation = task
        defer { preparation = nil }
        try await task.value
    }

    func transcribe(audio: [Float], language: DictationLanguage, vocabularyTerms: [String]) async throws -> String {
        guard let whisper else { throw ServiceError.modelNotReady }

        // Layer 1 of custom-vocabulary accuracy: bias the decoder with the user's terms.
        let promptTokens = Self.promptTokens(for: vocabularyTerms, tokenizer: whisper.tokenizer)

        let options = DecodingOptions(
            task: .transcribe,
            language: language.whisperCode,
            temperature: 0,
            usePrefillPrompt: true,
            detectLanguage: language == .auto,
            skipSpecialTokens: true,
            promptTokens: promptTokens
        )
        let results = try await whisper.transcribe(audioArray: audio, decodeOptions: options)
        return results
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Model loading

    private static let folderDefaultsKey = "modelFolder.\(modelVariant)"

    private func loadModel(onPhase: @escaping @Sendable (ModelPreparationPhase) -> Void) async throws {
        let base = AppPaths.modelsDirectory
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        let folder: URL
        if let cached = Self.completeLocalModelFolder() {
            // Fully downloaded earlier: no network needed.
            folder = cached
        } else {
            onPhase(.downloading(0))
            let report: @Sendable (Progress) -> Void = { onPhase(.downloading($0.fractionCompleted)) }
            folder = try await WhisperKit.download(variant: Self.modelVariant, downloadBase: base, progressCallback: report)
            UserDefaults.standard.set(folder.path, forKey: Self.folderDefaultsKey)
        }

        onPhase(.loading)
        let config = WhisperKitConfig(
            downloadBase: base,
            modelFolder: folder.path,
            verbose: false,
            prewarm: true,
            load: true,
            download: false
        )
        whisper = try await WhisperKit(config)
    }

    /// Path of a previously completed download, if all three Core ML models are still on disk.
    private static func completeLocalModelFolder() -> URL? {
        guard let path = UserDefaults.standard.string(forKey: folderDefaultsKey) else { return nil }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        let required = ["MelSpectrogram", "AudioEncoder", "TextDecoder"]
        let complete = required.allSatisfy { name in
            ["mlmodelc", "mlpackage"].contains { FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(name).\($0)").path) }
        }
        return complete ? folder : nil
    }

    // MARK: - Prompt

    /// Builds " Efimer, Kubernetes, …." and tokenizes it with the loaded model's tokenizer, within a token budget.
    static func promptTokens(for terms: [String], tokenizer: (any WhisperTokenizer)?) -> [Int]? {
        guard let tokenizer else { return nil }
        let cleaned = terms
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return nil }

        var included: [String] = []
        var best: [Int] = []
        for term in cleaned {
            // Leading space: Whisper's BPE treats " word" and "word" as different tokens.
            let encoded = tokenizer.encode(text: " " + (included + [term]).joined(separator: ", ") + ".")
            if encoded.count > maxPromptTokens { break }
            included.append(term)
            best = encoded
        }
        return best.isEmpty ? nil : best
    }
}
