import Foundation

/// Small deterministic PRNG (SplitMix64) so demo feeds and tests are
/// reproducible across runs and platforms — Python's `random.Random(seed)`
/// counterpart for this port.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        // Avoid the all-zero fixed point.
        state = (seed == 0) ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform double in [0, 1).
    public mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    /// Uniform double in [lo, hi).
    public mutating func uniform(_ lo: Double, _ hi: Double) -> Double {
        lo + (hi - lo) * unit()
    }

    /// Integer in [0, upperBound).
    public mutating func integer(upperBound: Int) -> Int {
        guard upperBound > 0 else { return 0 }
        let value = Int(unit() * Double(upperBound))
        return min(value, upperBound - 1)
    }

    /// Inclusive integer range, like Python's randint.
    public mutating func randint(_ lo: Int, _ hi: Int) -> Int {
        guard hi > lo else { return lo }
        return lo + integer(upperBound: hi - lo + 1)
    }

    public mutating func pick<T>(_ items: [T]) -> T {
        items[integer(upperBound: items.count)]
    }

    public mutating func chance(_ probability: Double) -> Bool {
        unit() < probability
    }

    /// Weighted choice over (item, weight) pairs; weights need not sum to 1.
    public mutating func weightedPick<T>(_ pairs: [(item: T, weight: Double)]) -> T {
        precondition(!pairs.isEmpty, "weightedPick needs at least one pair")
        let total = pairs.reduce(0) { $0 + $1.weight }
        var threshold = unit() * total
        for pair in pairs {
            threshold -= pair.weight
            if threshold < 0 { return pair.item }
        }
        return pairs[pairs.count - 1].item
    }
}