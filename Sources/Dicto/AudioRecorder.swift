import AVFoundation

/// Captures the default input device and accumulates 16 kHz mono Float32 samples (the format Whisper expects).
final class AudioRecorder: @unchecked Sendable {
    enum RecorderError: LocalizedError {
        case noInputDevice
        case converterUnavailable

        var errorDescription: String? {
            switch self {
            case .noInputDevice: "No input microphone is available."
            case .converterUnavailable: "Could not set up audio conversion to 16 kHz."
            }
        }
    }

    static let sampleRate: Double = 16_000

    /// Called from the audio thread with a 0...1 level. Set before `start()`.
    var onLevel: (@Sendable (Float) -> Void)?

    private let lock = NSLock()
    private var samples: [Float] = []
    private var engine: AVAudioEngine?

    var isRecording: Bool { engine != nil }

    func start() throws {
        guard engine == nil else { return }

        // A fresh engine per recording so a changed default input device (AirPods, USB mic…) is picked up.
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { throw RecorderError.noInputDevice }
        guard
            let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: inputFormat, to: targetFormat)
        else { throw RecorderError.converterUnavailable }

        lock.lock()
        samples.removeAll(keepingCapacity: true)
        lock.unlock()

        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            self?.process(buffer, converter: converter, targetFormat: targetFormat)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine
    }

    /// Stops capturing and returns everything recorded since `start()`.
    func stop() -> [Float] {
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        lock.lock()
        defer { lock.unlock() }
        let result = samples
        samples = []
        return result
    }

    // MARK: - Audio thread

    private func process(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter, targetFormat: AVAudioFormat) {
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, conversionError == nil,
              let channel = output.floatChannelData?[0], output.frameLength > 0 else { return }

        let chunk = UnsafeBufferPointer(start: channel, count: Int(output.frameLength))
        lock.lock()
        samples.append(contentsOf: chunk)
        lock.unlock()

        if let onLevel {
            var sum: Float = 0
            for value in chunk { sum += value * value }
            let rms = (sum / Float(chunk.count)).squareRoot()
            let decibels = 20 * log10(max(rms, 1e-7))
            onLevel(min(max((decibels + 50) / 50, 0), 1))
        }
    }
}
