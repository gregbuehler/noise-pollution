import AVFoundation
import Foundation
import os

/// Parameters written by the main thread and read by the audio render thread.
///
/// Every field is a naturally-aligned word-sized primitive, so reads and writes
/// are atomic on Apple silicon and we can avoid a lock in the render callback
/// (taking a lock there risks priority inversion and dropouts). Values may be
/// observed a buffer late, which is inaudible because gain is smoothed anyway.
final class AudioParameters: @unchecked Sendable {
    var kindIndex: Int32 = NoiseKind.pink.audioIndex
    /// Where the gain ramp is heading. 0 while fading out.
    var targetGain: Float = 0
    /// Per-sample one-pole coefficient for the gain ramp.
    var smoothing: Float = 0.0001
}

/// Mutable DSP state. Touched only by the render thread after construction.
private final class RenderState: @unchecked Sendable {
    var left: NoiseVoice
    var right: NoiseVoice
    var gain: Float = 0

    init(sampleRate: Float) {
        left = NoiseVoice(seed: 0x9E37_79B9, sampleRate: sampleRate)
        right = NoiseVoice(seed: 0x85EB_CA6B, sampleRate: sampleRate)
    }

    func prepare(sampleRate: Float) {
        left.prepare(sampleRate: sampleRate)
        right.prepare(sampleRate: sampleRate)
    }
}

/// Owns the AVAudioEngine graph and translates high-level intent
/// (play/stop/kind/volume) into smoothed parameter changes.
@MainActor
final class NoiseEngine {
    /// Time for the gain ramp to effectively complete, in seconds.
    private static let fadeDuration: Double = 0.25

    private let logger = Logger(subsystem: "dev.gbuehler.NoisePollution", category: "engine")
    private let parameters = AudioParameters()

    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var renderState: RenderState?
    private var stopWorkItem: DispatchWorkItem?
    private var configObserver: NSObjectProtocol?

    /// Last requested linear amplitude (already volume-curved), retained so a
    /// kind change or engine rebuild can restore it.
    private var desiredAmplitude: Float = 0
    private var isRunning = false

    // MARK: - Public control

    func setKind(_ kind: NoiseKind) {
        parameters.kindIndex = kind.audioIndex
    }

    /// - Parameter amplitude: linear output amplitude in 0...1.
    func setAmplitude(_ amplitude: Float) {
        desiredAmplitude = max(0, min(amplitude, 1))
        if isRunning {
            parameters.targetGain = desiredAmplitude
        }
    }

    func start() {
        stopWorkItem?.cancel()
        stopWorkItem = nil

        do {
            try ensureEngineRunning()
        } catch {
            logger.error("failed to start audio engine: \(error.localizedDescription, privacy: .public)")
            return
        }

        isRunning = true
        parameters.targetGain = desiredAmplitude
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        parameters.targetGain = 0

        // Let the ramp reach silence before tearing the graph down, otherwise we
        // truncate mid-waveform and get an audible click.
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isRunning else { return }
            self.teardownEngine()
        }
        stopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fadeDuration + 0.05, execute: work)
    }

    // MARK: - Graph lifecycle

    private func ensureEngineRunning() throws {
        if let engine, engine.isRunning { return }
        if engine != nil { teardownEngine() }

        let engine = AVAudioEngine()
        // Match the current output device so the engine doesn't insert a
        // resampler; falls back to 48k if the device reports something odd.
        let outputRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sampleRate = outputRate > 0 ? outputRate : 48_000
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw NoiseEngineError.unsupportedFormat(sampleRate)
        }

        let state = RenderState(sampleRate: Float(sampleRate))
        parameters.smoothing = Self.smoothingCoefficient(
            seconds: Self.fadeDuration,
            sampleRate: Float(sampleRate)
        )

        let parameters = self.parameters
        let source = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let kind = NoiseKind.fromAudioIndex(parameters.kindIndex)
            let trim = kind.trim
            let target = parameters.targetGain * trim
            let smoothing = parameters.smoothing

            // Grab the two channel pointers once rather than per sample.
            let leftPtr = buffers.count > 0 ? buffers[0].mData?.assumingMemoryBound(to: Float.self) : nil
            let rightPtr = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil

            var gain = state.gain
            for frame in 0..<Int(frameCount) {
                gain += smoothing * (target - gain)
                let l = softClip(state.left.render(kind) * gain)
                let r = softClip(state.right.render(kind) * gain)
                leftPtr?[frame] = l
                rightPtr?[frame] = r
            }
            state.gain = gain

            // Mono or >2 channel devices: replicate channel 0 across the rest.
            if buffers.count > 2, let leftPtr {
                for channel in 2..<buffers.count {
                    guard let dst = buffers[channel].mData?.assumingMemoryBound(to: Float.self) else { continue }
                    dst.update(from: leftPtr, count: Int(frameCount))
                }
            }
            return noErr
        }

        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()

        self.engine = engine
        self.sourceNode = source
        self.renderState = state
        observeConfigurationChanges(for: engine)
        logger.info("audio engine started at \(sampleRate, privacy: .public) Hz")
    }

    private func teardownEngine() {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
            self.configObserver = nil
        }
        if let engine {
            engine.stop()
            if let sourceNode {
                engine.detach(sourceNode)
            }
        }
        engine = nil
        sourceNode = nil
        renderState = nil
    }

    /// Output device changes (headphones in/out, display sleep) invalidate the
    /// graph's format. Rebuild it, preserving play state.
    private func observeConfigurationChanges(for engine: AVAudioEngine) {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning else { return }
                self.logger.info("audio configuration changed; rebuilding graph")
                self.teardownEngine()
                self.start()
            }
        }
    }

    /// One-pole coefficient that lands within ~1% of target after `seconds`.
    private static func smoothingCoefficient(seconds: Double, sampleRate: Float) -> Float {
        let samples = max(Float(seconds) * sampleRate, 1)
        return 1 - expf(-4.6 / samples)
    }
}

enum NoiseEngineError: LocalizedError {
    case unsupportedFormat(Double)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let rate):
            "Could not create a stereo audio format at \(Int(rate)) Hz."
        }
    }
}
