#if DEBUG
import Foundation

// MARK: - Deterministic randomness for scenarios
//
// Scenario output must be identical for the same seed in every process, so nothing here uses
// `Hasher`, `hashValue`, or the system random source. Each concern gets its own stream seeded
// from `scenario.seed` and a stable name, so toggling one tracker or adding one food does not
// reshuffle the draws every other concern sees.

/// SplitMix64. Small, fast, and well distributed for simulation purposes (not cryptography).
struct ScenarioRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in [0, 1). Consumes exactly one draw.
    mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    /// Uniform integer in the closed range. Consumes exactly one draw.
    mutating func int(_ range: ClosedRange<Int>) -> Int {
        let span = Double(range.upperBound - range.lowerBound + 1)
        return min(range.upperBound, range.lowerBound + Int(unit() * span))
    }

    /// Standard normal via Box–Muller. Consumes exactly two draws.
    mutating func gaussian() -> Double {
        let u1 = max(unit(), 1e-12)
        let u2 = unit()
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

enum ScenarioStream {
    /// FNV-1a, 64-bit. Stable across launches, unlike `Hasher`.
    static func fnv1a(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }

    /// An independent stream for one named concern, e.g. `"food:Wine"` or `"flare"`.
    static func make(seed: UInt64, _ name: String) -> ScenarioRandom {
        ScenarioRandom(seed: seed ^ fnv1a(name))
    }
}
#endif
