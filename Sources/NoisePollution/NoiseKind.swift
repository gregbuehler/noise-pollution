import Foundation

/// The colours of noise this app can generate.
///
/// `trim` is a per-kind output scale that equalises perceived loudness, so
/// switching kinds at a fixed volume doesn't produce a jump. Values were tuned
/// by matching RMS after the spectral shaping in `NoiseVoice`.
enum NoiseKind: String, CaseIterable, Identifiable, Sendable {
    case white
    case pink
    case brown
    case green
    case rain

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .white: "White"
        case .pink: "Pink"
        case .brown: "Brown"
        case .green: "Green"
        case .rain: "Rain"
        }
    }

    /// Short description shown under the picker.
    var blurb: String {
        switch self {
        case .white: "Flat spectrum. Bright and hissy."
        case .pink: "−3 dB/octave. Balanced, natural."
        case .brown: "−6 dB/octave. Deep, rumbling."
        case .green: "Mid-focused around 500 Hz."
        case .rain: "Filtered noise with slow gusts."
        }
    }

    var symbolName: String {
        switch self {
        case .white: "sun.max"
        case .pink: "waveform"
        case .brown: "water.waves"
        case .green: "leaf"
        case .rain: "cloud.rain"
        }
    }

    /// Loudness-matching output scale. Derived by measuring 10 s of each kind's
    /// RMS after spectral shaping and normalising them all to ~0.16, then easing
    /// the bright kinds down a little since high-tilted noise reads louder than
    /// its RMS suggests.
    var trim: Float {
        switch self {
        case .white: 0.28
        case .pink: 0.85
        case .brown: 0.80
        case .green: 1.30
        case .rain: 0.52
        }
    }

    /// Stable index used to hand the selection to the audio thread as a plain Int.
    var audioIndex: Int32 {
        Int32(NoiseKind.allCases.firstIndex(of: self) ?? 0)
    }

    static func fromAudioIndex(_ index: Int32) -> NoiseKind {
        let all = NoiseKind.allCases
        let i = Int(index)
        return all.indices.contains(i) ? all[i] : .pink
    }
}
