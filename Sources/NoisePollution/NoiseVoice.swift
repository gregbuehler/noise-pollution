import Foundation

// MARK: - PRNG

/// xorshift128 — fast, allocation-free, and safe to call from the audio thread.
/// (`SystemRandomNumberGenerator` is not real-time safe.)
struct XorShift {
    private var s0: UInt32
    private var s1: UInt32
    private var s2: UInt32
    private var s3: UInt32

    init(seed: UInt32) {
        // splitmix-ish scramble so nearby seeds decorrelate immediately.
        var x = seed | 1
        func next() -> UInt32 {
            x ^= x << 13
            x ^= x >> 17
            x ^= x << 5
            return x
        }
        s0 = next()
        s1 = next()
        s2 = next()
        s3 = next()
    }

    /// Uniform sample in [-1, 1).
    mutating func nextBipolar() -> Float {
        let t = s0 ^ (s0 << 11)
        s0 = s1
        s1 = s2
        s2 = s3
        s3 = (s3 ^ (s3 >> 19)) ^ (t ^ (t >> 8))
        // Top 24 bits -> [0,1), then map to [-1,1).
        let unit = Float(s3 >> 8) * (1.0 / 16_777_216.0)
        return unit * 2.0 - 1.0
    }
}

// MARK: - Filter primitives

/// One-pole lowpass. `hp = input - lowpass(input)` gives the matching highpass.
private struct OnePole {
    private var z: Float = 0
    private var a: Float = 0

    mutating func setCutoff(_ hz: Float, sampleRate: Float) {
        let clamped = min(max(hz, 1), sampleRate * 0.45)
        a = 1 - expf(-2 * .pi * clamped / sampleRate)
    }

    mutating func lowpass(_ x: Float) -> Float {
        z += a * (x - z)
        return z
    }

    mutating func highpass(_ x: Float) -> Float {
        x - lowpass(x)
    }
}

/// Cytomic (Andrew Simper) topology-preserving-transform state variable filter.
/// Stable under modulation and cheap; we only need the bandpass tap.
private struct StateVariableFilter {
    private var ic1eq: Float = 0
    private var ic2eq: Float = 0
    private var a1: Float = 0
    private var a2: Float = 0
    private var a3: Float = 0

    mutating func configure(cutoff hz: Float, q: Float, sampleRate: Float) {
        let clamped = min(max(hz, 10), sampleRate * 0.45)
        let g = tanf(.pi * clamped / sampleRate)
        let k = 1 / max(q, 0.05)
        a1 = 1 / (1 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
    }

    mutating func bandpass(_ v0: Float) -> Float {
        let v3 = v0 - ic2eq
        let v1 = a1 * ic1eq + a2 * v3
        let v2 = ic2eq + a2 * ic1eq + a3 * v3
        ic1eq = 2 * v1 - ic1eq
        ic2eq = 2 * v2 - ic2eq
        return v1
    }
}

// MARK: - Voice

/// A single mono noise generator holding all filter state for every kind.
///
/// One instance per output channel, each with its own seed, so the stereo image
/// is decorrelated (much more pleasant on headphones than a mono-doubled hiss).
/// Deliberately a struct with a monolithic `switch` rather than a protocol
/// existential — no retain/release or witness-table dispatch in the render loop.
struct NoiseVoice {
    private var rng: XorShift

    // Paul Kellet's refined pink-noise filter bank (6 poles + feedforward term).
    private var p0: Float = 0
    private var p1: Float = 0
    private var p2: Float = 0
    private var p3: Float = 0
    private var p4: Float = 0
    private var p5: Float = 0
    private var p6: Float = 0

    // Brown noise leaky integrator.
    private var brownState: Float = 0

    // Green noise mid-band resonator.
    private var greenBand = StateVariableFilter()

    // Rain: two highpasses to tilt bright, one lowpass to take the edge off,
    // and a heavily-smoothed noise source that acts as a slow gust LFO.
    private var rainHigh1 = OnePole()
    private var rainHigh2 = OnePole()
    private var rainLow = OnePole()
    private var gust: Float = 0
    private var gustCoefficient: Float = 0

    init(seed: UInt32, sampleRate: Float) {
        rng = XorShift(seed: seed)
        prepare(sampleRate: sampleRate)
    }

    /// Recompute every coefficient for a new sample rate (device change, etc).
    mutating func prepare(sampleRate: Float) {
        let sr = max(sampleRate, 8000)
        greenBand.configure(cutoff: 500, q: 0.85, sampleRate: sr)
        rainHigh1.setCutoff(700, sampleRate: sr)
        rainHigh2.setCutoff(700, sampleRate: sr)
        rainLow.setCutoff(6500, sampleRate: sr)
        // ~1.5 s time constant: gusts swell and fade rather than flutter.
        gustCoefficient = 1 - expf(-1 / (1.5 * sr))
    }

    mutating func render(_ kind: NoiseKind) -> Float {
        let white = rng.nextBipolar()

        switch kind {
        case .white:
            return white

        case .pink:
            return pink(white)

        case .brown:
            // Leaky integration of white noise: 1/f^2 spectrum. The leak keeps
            // DC from wandering off, which a pure integrator would do.
            brownState = (brownState + 0.02 * white) / 1.02
            return brownState * 3.5

        case .green:
            // Broad mid hump: pink noise plus a low-Q bandpass around 500 Hz.
            let source = pink(white)
            let band = greenBand.bandpass(source)
            return source * 0.35 + band * 1.30

        case .rain:
            var v = rainHigh1.highpass(white)
            v = rainHigh2.highpass(v)
            v = rainLow.lowpass(v)
            // Smooth white down to a sub-Hz wander, then use it to breathe the
            // amplitude so it reads as weather instead of a static hiss.
            gust += gustCoefficient * (white - gust)
            // A one-pole this slow shrinks amplitude by ~sqrt(coeff/2), so the
            // raw state sits around ±0.005. Scale it back up before clamping.
            let shaped = max(min(gust * 300, 1), -1)
            let envelope = 1 + 0.45 * shaped
            return v * envelope
        }
    }

    private mutating func pink(_ white: Float) -> Float {
        p0 = 0.99886 * p0 + white * 0.0555179
        p1 = 0.99332 * p1 + white * 0.0750759
        p2 = 0.96900 * p2 + white * 0.1538520
        p3 = 0.86650 * p3 + white * 0.3104856
        p4 = 0.55000 * p4 + white * 0.5329522
        p5 = -0.7616 * p5 - white * 0.0168980
        let out = p0 + p1 + p2 + p3 + p4 + p5 + p6 + white * 0.5362
        p6 = white * 0.115926
        return out * 0.11
    }
}

// MARK: - Output stage

/// Cheap soft clipper. Protects against the occasional peak from the resonant
/// paths (green/rain) without audibly compressing normal material.
@inline(__always)
func softClip(_ x: Float) -> Float {
    if x > 1.5 { return 1 }
    if x < -1.5 { return -1 }
    // Cubic saturator, unity slope at zero.
    return x - (x * x * x) / 6.75
}
