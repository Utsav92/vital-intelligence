import Foundation

public enum ForecastMethod: String, Codable, Sendable, CaseIterable {
    case lastValue = "Yesterday"
    case weekMean = "7-day average"
    case weekday = "Same weekday"
    case ridge = "Ridge regression"
}

public struct ForecastEvaluation: Codable, Sendable, Hashable {
    public var method: ForecastMethod
    public var mae: Double
    public var rmse: Double
    public var count: Int
}

public struct ModelPrediction: Codable, Sendable, Hashable, Identifiable {
    public var name: String
    public var unit: String
    public var value: Double
    public var method: ForecastMethod
    /// Walk-forward error of every method on this user's own history.
    public var evaluations: [ForecastEvaluation]
    public var id: String { name }
    public var typicalError: Double? { evaluations.first { $0.method == method }?.mae }
}

/// Model C. Each prediction is made from earlier observations only.
public enum Forecaster {
    /// Lags 1, 2 and 7, trailing 7-day mean, and weekend flag. Index `i` is the day being predicted.
    public static func features(_ series: [Double?], at i: Int, weekdays: [Int]) -> [Double]? {
        guard i >= 7, i < weekdays.count, let l1 = series[i - 1] else { return nil }
        let window = series[(i - 7)..<i].compactMap { $0 }
        guard window.count >= 4, let m = Stats.mean(window) else { return nil }
        let weekend: Double = (weekdays[i] == 1 || weekdays[i] == 7) ? 1 : 0
        return [l1, series[i - 2] ?? m, series[i - 7] ?? m, m, weekend]
    }

    static func predict(_ method: ForecastMethod, _ series: [Double?], at i: Int, weekdays: [Int]) -> Double? {
        let past = series[0..<i]
        switch method {
        case .lastValue: return past.last ?? nil
        case .weekMean: return Stats.mean(past.suffix(7).compactMap { $0 })
        case .weekday:
            let same = (0..<i).filter { weekdays[$0] == weekdays[i] }.suffix(4).compactMap { series[$0] }
            return Stats.mean(same)
        case .ridge:
            var rows: [[Double]] = [], y: [Double] = []
            for j in 7..<max(7, i) {
                if let f = features(series, at: j, weekdays: weekdays), let target = series[j] {
                    rows.append(f)
                    y.append(target)
                }
            }
            guard rows.count >= 21, let x = features(series, at: i, weekdays: weekdays) else { return nil }
            return ridge(rows, y, predict: x, lambda: 5)
        }
    }

    /// Ridge regression on standardised features, solved by Gaussian elimination.
    static func ridge(_ rows: [[Double]], _ y: [Double], predict x: [Double], lambda: Double) -> Double? {
        let p = x.count
        let means = (0..<p).map { j in Stats.mean(rows.map { $0[j] }) ?? 0 }
        let sds = (0..<p).map { j in max(Stats.standardDeviation(rows.map { $0[j] }) ?? 1, 1e-9) }
        let z = rows.map { r in (0..<p).map { (r[$0] - means[$0]) / sds[$0] } }
        let ym = Stats.mean(y) ?? 0
        var a = [[Double]](repeating: [Double](repeating: 0, count: p + 1), count: p)
        for (r, target) in zip(z, y) {
            for i in 0..<p {
                for j in 0..<p { a[i][j] += r[i] * r[j] }
                a[i][p] += r[i] * (target - ym)
            }
        }
        for i in 0..<p { a[i][i] += lambda }
        for c in 0..<p {
            guard let pivot = (c..<p).max(by: { abs(a[$0][c]) < abs(a[$1][c]) }), abs(a[pivot][c]) > 1e-12 else { return nil }
            a.swapAt(c, pivot)
            for r in 0..<p where r != c {
                let f = a[r][c] / a[c][c]
                for k in c...p { a[r][k] -= f * a[c][k] }
            }
        }
        return (0..<p).reduce(ym) { $0 + (x[$1] - means[$1]) / sds[$1] * (a[$1][p] / a[$1][$1]) }
    }

    /// Walk-forward evaluation over the last `holdout` days on a common set of days.
    public static func evaluate(_ series: [Double?], weekdays: [Int], holdout: Int = 28) -> [ForecastEvaluation] {
        var errors: [ForecastMethod: [Double]] = [:]
        for i in max(8, series.count - holdout)..<max(8, series.count) {
            guard let actual = series[i] else { continue }
            let preds = ForecastMethod.allCases.compactMap { m in predict(m, series, at: i, weekdays: weekdays).map { (m, $0) } }
            guard preds.count == ForecastMethod.allCases.count else { continue }
            for (m, p) in preds { errors[m, default: []].append(p - actual) }
        }
        return ForecastMethod.allCases.compactMap { m in
            guard let e = errors[m], e.count >= 7 else { return nil }
            return ForecastEvaluation(method: m, mae: Stats.mean(e.map(abs))!, rmse: Stats.mean(e.map { $0 * $0 })!.squareRoot(), count: e.count)
        }
    }

    public static let testDays = 14

    /// Predicts the value following `series`. Chronological split: the method is chosen on a
    /// validation window, and the reported errors come from the later `testDays`, which played no
    /// part in the choice. Gains under 3% fall back to the simpler 7-day average.
    public static func forecast(name: String, unit: String, series: [Double?], dates: [Date], next: Date,
                                calendar: Calendar = .current) -> ModelPrediction? {
        guard series.count == dates.count, series.count > testDays + 35, series.compactMap({ $0 }).count >= 35 else { return nil }
        let weekdays = (dates + [next]).map { calendar.component(.weekday, from: $0) }
        let cut = series.count - testDays
        let validation = evaluate(Array(series[..<cut]), weekdays: Array(weekdays[..<cut]))
        guard var best = validation.min(by: { $0.mae < $1.mae }) else { return nil }
        if let simple = validation.first(where: { $0.method == .weekMean }), best.mae > simple.mae * 0.97 { best = simple }
        guard let value = predict(best.method, series + [nil], at: series.count, weekdays: weekdays) else { return nil }
        let test = evaluate(series, weekdays: weekdays, holdout: testDays)
        return ModelPrediction(name: name, unit: unit, value: value, method: best.method, evaluations: test)
    }
}
