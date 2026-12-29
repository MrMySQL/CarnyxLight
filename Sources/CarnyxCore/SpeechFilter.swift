import Foundation

/// Removes a constant offset and low hum (below about 120 Hz) that would otherwise drown the voice.
public struct SpeechFilter: Sendable {
    private struct Memory { var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0 }
    private let b0, b1, b2, a1, a2: Double
    private var memory: [Memory]
    public let channels: Int
    public let sampleRate: Double

    public init(sampleRate: Double, channels: Int, cutoff: Double = 120) {
        self.sampleRate = sampleRate
        self.channels = max(channels, 1)
        memory = Array(repeating: Memory(), count: self.channels)
        // Second-order Butterworth high-pass.
        let w = 2 * Double.pi * cutoff / sampleRate
        let alpha = sin(w) / 2.squareRoot(), c = cos(w), a0 = 1 + alpha
        b0 = (1 + c) / 2 / a0
        b1 = -(1 + c) / a0
        b2 = b0
        a1 = -2 * c / a0
        a2 = (1 - alpha) / a0
    }

    /// Loudness (RMS) of interleaved samples after filtering.
    public mutating func loudness(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        var sum = 0.0
        for (i, sample) in samples.enumerated() {
            let x = sample.isFinite ? Double(sample) : 0
            let k = i % channels
            var m = memory[k]
            let y = b0 * x + b1 * m.x1 + b2 * m.x2 - a1 * m.y1 - a2 * m.y2
            m = Memory(x1: x, x2: m.x1, y1: y, y2: m.y1)
            memory[k] = m
            sum += y * y
        }
        return (sum / Double(samples.count)).squareRoot()
    }
}
