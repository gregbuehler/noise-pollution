import Observation
import SwiftUI

/// Single source of truth for the UI. Persists selection and volume, and maps
/// the slider's 0...1 position through a perceptual curve before handing it to
/// the engine.
@MainActor
@Observable
final class NoiseController {
    private enum Keys {
        static let kind = "noiseKind"
        static let volume = "volume"
        static let wasPlaying = "wasPlaying"
    }

    /// Slider position, 0...1. Not the same as output amplitude — see `amplitude`.
    var volume: Double {
        didSet {
            guard volume != oldValue else { return }
            defaults.set(volume, forKey: Keys.volume)
            engine.setAmplitude(Self.amplitude(forVolume: volume))
        }
    }

    var kind: NoiseKind {
        didSet {
            guard kind != oldValue else { return }
            defaults.set(kind.rawValue, forKey: Keys.kind)
            engine.setKind(kind)
        }
    }

    var isPlaying: Bool = false {
        didSet {
            guard isPlaying != oldValue else { return }
            defaults.set(isPlaying, forKey: Keys.wasPlaying)
            if isPlaying {
                engine.start()
            } else {
                engine.stop()
            }
        }
    }

    /// Set when launch-at-login needs the user to do something.
    var loginItemMessage: String?

    /// Mirrors `SMAppService` status. Mutate through `setLaunchAtLogin(_:)`
    /// rather than assigning, so the UI can only ever show the real state.
    private(set) var launchAtLogin: Bool = false

    private let engine = NoiseEngine()
    private let defaults = UserDefaults.standard

    init() {
        defaults.register(defaults: [Keys.volume: 0.4])
        volume = defaults.double(forKey: Keys.volume)
        kind = NoiseKind(rawValue: defaults.string(forKey: Keys.kind) ?? "") ?? .pink
        launchAtLogin = LaunchAtLogin.isEnabled

        // Swift does not run property observers for assignments made inside an
        // initializer, so every `didSet` side effect above has to be performed
        // by hand here — including starting playback.
        engine.setKind(kind)
        engine.setAmplitude(Self.amplitude(forVolume: volume))

        // Resume where we left off, so a login-item launch starts making noise.
        if defaults.bool(forKey: Keys.wasPlaying) {
            isPlaying = true
            engine.start()
        }
    }

    func toggle() {
        isPlaying.toggle()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard enabled != launchAtLogin else { return }
        loginItemMessage = LaunchAtLogin.setEnabled(enabled)
        // Trust the system's reported status over our request: registration can
        // silently land in `requiresApproval` instead of `enabled`.
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    /// Re-read status when the popover opens, in case it changed in System Settings.
    func refreshLaunchAtLogin() {
        let actual = LaunchAtLogin.isEnabled
        if actual != launchAtLogin {
            launchAtLogin = actual
        }
        if actual {
            loginItemMessage = nil
        }
    }

    func nudgeVolume(by delta: Double) {
        volume = min(max(volume + delta, 0), 1)
    }

    /// Percentage shown next to the slider.
    var volumePercent: Int {
        Int((volume * 100).rounded())
    }

    /// Menu bar glyph. SF Symbols' variable-value rendering fills the waveform
    /// bars in proportion to volume, giving a free level indicator.
    var statusSymbol: String {
        isPlaying ? "waveform" : "waveform.slash"
    }

    var statusSymbolValue: Double {
        isPlaying ? max(volume, 0.05) : 0
    }

    /// Perceptual volume curve. A linear slider feels top-heavy because loudness
    /// is roughly logarithmic; an exponent near 3 tracks the ear much better and
    /// leaves usable resolution at the quiet end where this app actually lives.
    private static func amplitude(forVolume volume: Double) -> Float {
        guard volume > 0 else { return 0 }
        return Float(pow(volume, 3.0))
    }
}
