import Foundation

/// Five heart rate zones. Estimated from age unless the user sets a maximum.
public struct HeartRateZones: Codable, Sendable, Hashable {
    public var maximum: Double
    public var isUserDefined: Bool

    public init(age: Int, userMaximum: Double? = nil) {
        maximum = userMaximum ?? 208 - 0.7 * Double(age)
        isUserDefined = userMaximum != nil
    }
    public static let fractions = [0.5, 0.6, 0.7, 0.8, 0.9]
    public static let names = ["Very light", "Light", "Moderate", "Hard", "Very hard"]
    public var lowerBounds: [Double] { Self.fractions.map { ($0 * maximum).rounded() } }
    /// 0 means below zone 1.
    public func zone(for bpm: Double) -> Int { lowerBounds.lastIndex { bpm >= $0 }.map { $0 + 1 } ?? 0 }
    public var sourceDescription: String {
        isUserDefined ? "Based on your maximum of \(Int(maximum)) bpm" : "Estimated from age (208 − 0.7 × age)"
    }
}
