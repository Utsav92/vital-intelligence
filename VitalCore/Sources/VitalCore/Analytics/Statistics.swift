import Foundation

public enum Stats {
    public static func mean(_ x: [Double]) -> Double? { x.isEmpty ? nil : x.reduce(0, +) / Double(x.count) }

    public static func median(_ x: [Double]) -> Double? {
        guard !x.isEmpty else { return nil }
        let s = x.sorted()
        let n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    /// Sample standard deviation (n − 1).
    public static func standardDeviation(_ x: [Double]) -> Double? {
        guard x.count > 1, let m = mean(x) else { return nil }
        return (x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count - 1)).squareRoot()
    }

    public static func medianAbsoluteDeviation(_ x: [Double]) -> Double? {
        guard let m = median(x) else { return nil }
        return median(x.map { abs($0 - m) })
    }

    /// Exponential moving average. Missing values keep the previous average.
    public static func ema(_ x: [Double?], alpha: Double) -> [Double?] {
        var state: Double?
        return x.map { v in
            if let v { state = state.map { alpha * v + (1 - alpha) * $0 } ?? v }
            return state
        }
    }

    /// Trailing window statistic that ignores missing values and needs `minCount` observations.
    public static func rolling(_ x: [Double?], window: Int, minCount: Int = 1, _ f: ([Double]) -> Double?) -> [Double?] {
        x.indices.map { i in
            let slice = x[max(0, i - window + 1)...i].compactMap { $0 }
            return slice.count >= minCount ? f(slice) : nil
        }
    }

    public static func rollingMean(_ x: [Double?], window: Int, minCount: Int = 1) -> [Double?] {
        rolling(x, window: window, minCount: minCount, mean)
    }

    public static func rollingMedian(_ x: [Double?], window: Int, minCount: Int = 1) -> [Double?] {
        rolling(x, window: window, minCount: minCount, median)
    }

    public static func pearson(_ x: [Double], _ y: [Double]) -> Double? {
        guard x.count == y.count, x.count >= 10, let mx = mean(x), let my = mean(y) else { return nil }
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for (a, b) in zip(x, y) {
            sxy += (a - mx) * (b - my)
            sxx += (a - mx) * (a - mx)
            syy += (b - my) * (b - my)
        }
        return sxx > 0 && syy > 0 ? sxy / (sxx * syy).squareRoot() : nil
    }

    public static func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 100) -> Double { min(hi, max(lo, v)) }
}
