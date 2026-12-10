import XCTest
@testable import VitalCore

final class Fixtures {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }
    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    static let now = date(2026, 6, 15, 21)

    static func dataset(_ profile: SimulationProfile = .typical) async throws -> HealthDataset {
        var config = SimulationConfig()
        config.profile = profile
        return try await SimulatedHealthDataProvider(config: config).load(days: 90, now: now, calendar: calendar)
    }
    static func analysis(_ profile: SimulationProfile = .typical, checkIns: [Date: CheckIn] = [:]) async throws -> HealthAnalysis {
        HealthAnalysis.analyze(try await dataset(profile), settings: SharedSettings(demoMode: true), checkIns: checkIns, calendar: calendar)
    }
    /// Steady history for baseline tests: values alternate around the given centres.
    static func days(_ count: Int, rhr: (Int) -> Double?, hrv: (Int) -> Double? = { 50 + Double($0 % 3) }) -> [DailyHealthSummary] {
        (0..<count).map { i in
            var s = DailyHealthSummary(day: calendar.date(byAdding: .day, value: i, to: date(2026, 4, 1))!)
            s.values[.restingHeartRate] = rhr(i)
            s.values[.hrvSDNN] = hrv(i)
            return s
        }
    }
}

final class UnitConversionTests: XCTestCase {
    func testConversions() {
        XCTAssertEqual(UnitConversion.fahrenheit(celsius: 37), 98.6, accuracy: 0.001)
        XCTAssertEqual(UnitConversion.celsius(fahrenheit: 98.6), 37, accuracy: 0.001)
        XCTAssertEqual(UnitConversion.miles(meters: 1609.344), 1, accuracy: 1e-9)
        XCTAssertEqual(UnitConversion.pounds(kilograms: 1), 2.20462, accuracy: 1e-4)
        XCTAssertEqual(UnitConversion.millimolesPerLiter(milligramsPerDeciliter: 90), 4.995, accuracy: 0.001)
        XCTAssertEqual(UnitConversion.percent(fromSaturation: 0.97), 97, accuracy: 1e-9)
        XCTAssertEqual(UnitConversion.percent(fromSaturation: 97), 97)
    }
    func testFormatting() {
        XCTAssertEqual(MetricFormatter.format(nil, .heartRate).number, "—")
        XCTAssertEqual(MetricFormatter.format(5000, .distance, .metric).unit, "km")
        XCTAssertEqual(MetricFormatter.format(5000, .distance, .imperial).unit, "mi")
        XCTAssertEqual(MetricFormatter.duration(7 * 3600 + 5 * 60), "7h 5m")
        XCTAssertEqual(MetricFormatter.clock(3725), "1:02:05")
    }
}

final class AggregationTests: XCTestCase {
    let cal = Fixtures.calendar
    func sample(_ v: Double, _ start: Date, minutes: Double = 60, source: String = "Apple Watch", metric: HealthMetric = .steps) -> HealthSample {
        HealthSample(metric: metric, value: v, start: start, end: start.addingTimeInterval(minutes * 60), source: source)
    }

    func testOverlappingSourcesAreNotDoubleCounted() {
        let t = Fixtures.date(2026, 6, 1, 9)
        XCTAssertEqual(Aggregator.deduplicatedSum([sample(1000, t), sample(900, t, source: "iPhone")]), 1000, accuracy: 0.01)
    }
    func testPartialOverlapIsProrated() {
        let t = Fixtures.date(2026, 6, 1, 9)
        let phone = sample(600, t.addingTimeInterval(1800), source: "iPhone")
        XCTAssertEqual(Aggregator.deduplicatedSum([sample(1000, t), phone]), 1300, accuracy: 0.01)
    }
    func testExactDuplicatesRemoved() {
        let s = sample(500, Fixtures.date(2026, 6, 1, 9))
        XCTAssertEqual(Aggregator.deduplicatedSum([s, s, s]), 500, accuracy: 0.01)
    }
    func testSameSourceIntervalsAdd() {
        let t = Fixtures.date(2026, 6, 1, 9)
        XCTAssertEqual(Aggregator.deduplicatedSum([sample(100, t), sample(200, t.addingTimeInterval(3600))]), 300, accuracy: 0.01)
    }
    func testDayBoundariesAndMissingDays() {
        let samples = [sample(10, Fixtures.date(2026, 6, 1, 23, 30), minutes: 10), sample(20, Fixtures.date(2026, 6, 3, 0, 5), minutes: 10)]
        let days = Aggregator.dailySummaries(samples, days: 3, now: Fixtures.date(2026, 6, 3, 12), calendar: cal)
        XCTAssertEqual(days.map { $0[.steps] }, [10, nil, 20])
    }
    func testTimeZoneChangesTheDay() {
        let s = [sample(10, Fixtures.date(2026, 6, 1, 23, 30), minutes: 1)]
        var tokyo = cal
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let days = Aggregator.dailySummaries(s, days: 1, now: Fixtures.date(2026, 6, 1, 23, 45), calendar: tokyo)
        XCTAssertEqual(tokyo.component(.day, from: days[0].day), 2)
        XCTAssertEqual(days[0][.steps], 10)
    }
    func testDaylightSavingDayCount() {
        let days = Aggregator.dailySummaries([], days: 5, now: Fixtures.date(2026, 3, 10, 12), calendar: cal)
        XCTAssertEqual(days.map { cal.component(.day, from: $0.day) }, [6, 7, 8, 9, 10])
        XCTAssertTrue(days.allSatisfy { $0.values.isEmpty })
    }
    func testNonFiniteValuesIgnored() {
        let days = Aggregator.dailySummaries([sample(.nan, Fixtures.date(2026, 6, 1, 9), metric: .heartRate)], days: 1,
                                             now: Fixtures.date(2026, 6, 1, 12), calendar: cal)
        XCTAssertNil(days[0][.heartRate])
    }
}

final class SleepTests: XCTestCase {
    let cal = Fixtures.calendar
    func record(_ stage: SleepStage, _ start: Date, _ minutes: Double, _ source: String = "Apple Watch") -> SleepStageRecord {
        SleepStageRecord(stage: stage, start: start, end: start.addingTimeInterval(minutes * 60), source: source)
    }
    func testOverlappingRecordsResolve() {
        let t = Fixtures.date(2026, 6, 1, 23)
        let s = SleepAggregator.sessions(from: [
            record(.inBed, t, 480, "iPhone"), record(.asleep, t, 420, "iPhone"),
            record(.core, t, 120), record(.deep, t.addingTimeInterval(7200), 60),
            record(.awake, t.addingTimeInterval(10800), 30), record(.rem, t.addingTimeInterval(12600), 90),
        ], calendar: cal)
        XCTAssertEqual(s.count, 1)
        let n = s[0]
        XCTAssertEqual(n.night, Fixtures.date(2026, 6, 2))
        XCTAssertEqual(n.timeInBed, 480 * 60, accuracy: 1)
        XCTAssertEqual(n.duration(of: .deep), 3600, accuracy: 1)
        // 420 minutes of generic sleep minus the 30 recorded awake.
        XCTAssertEqual(n.totalSleep, 390 * 60, accuracy: 1)
        XCTAssertEqual(n.efficiency!, 390.0 / 480.0, accuracy: 0.001)
        XCTAssertTrue(zip(n.segments, n.segments.dropFirst()).allSatisfy { $0.end <= $1.start })
    }
    func testDurationOnlyHasNoEfficiencyOrStageScoring() {
        let n = SleepAggregator.sessions(from: [record(.asleep, Fixtures.date(2026, 6, 1, 23), 420)], calendar: cal)[0]
        XCTAssertFalse(n.hasStages)
        XCTAssertNil(n.efficiency)
        let score = SleepAnalytics.score(n, goalHours: 7, bedtimeVariability: 10)
        XCTAssertEqual(score.components.filter { $0.weight > 0 }.map(\.name), ["Duration"])
        XCTAssertEqual(score.score!, 100, accuracy: 0.01)
    }
    func testNapDoesNotReplaceNight() {
        let s = SleepAggregator.sessions(from: [
            record(.asleep, Fixtures.date(2026, 6, 1, 23), 420), record(.asleep, Fixtures.date(2026, 6, 2, 14), 30)], calendar: cal)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].totalSleep, 420 * 60, accuracy: 1)
    }
}

final class StatisticsTests: XCTestCase {
    func testBasics() {
        XCTAssertEqual(Stats.median([3, 1, 2]), 2)
        XCTAssertEqual(Stats.median([4, 1, 2, 3]), 2.5)
        XCTAssertNil(Stats.mean([]))
        XCTAssertEqual(Stats.standardDeviation([2, 4, 4, 4, 5, 5, 7, 9])!, 2.138, accuracy: 0.001)
        XCTAssertEqual(Stats.medianAbsoluteDeviation([1, 1, 2, 2, 4, 6, 9]), 1)
    }
    func testRollingAndEMAHandleMissing() {
        XCTAssertEqual(Stats.rollingMean([2, nil, 4, 6], window: 2), [2, 2, 4, 5])
        XCTAssertEqual(Stats.rollingMedian([nil, nil], window: 2), [nil, nil])
        XCTAssertEqual(Stats.ema([10, nil, 20], alpha: 0.5), [10, 10, 15])
    }
}

final class BaselineAndAnomalyTests: XCTestCase {
    let cal = Fixtures.calendar
    func testBaselineExcludesTargetDayAndNeedsHistory() {
        var days = Fixtures.days(30, rhr: { 58 + Double($0 % 3) })
        days[29].values[.restingHeartRate] = 200
        let b = PersonalBaseline.estimate(.restingHeartRate, from: days, before: days[29].day, calendar: cal)!
        XCTAssertEqual(b.median, 59)
        XCTAssertEqual(b.observedDays, 28)
        XCTAssertTrue(b.isReliable)
        XCTAssertFalse(PersonalBaseline.estimate(.restingHeartRate, from: days, before: days[8].day, calendar: cal)!.isReliable)
        XCTAssertNil(PersonalBaseline.estimate(.vo2Max, from: days, before: days[29].day, calendar: cal))
    }
    func testIsolatedSpikeIsNotFlagged() {
        let days = Fixtures.days(30, rhr: { $0 == 29 ? 75 : 58 + Double($0 % 3) })
        XCTAssertTrue(AnomalyDetector.detect(days, calendar: cal).isEmpty)
    }
    func testPersistentDeviationIsFlagged() {
        let days = Fixtures.days(30, rhr: { $0 >= 28 ? 72 : 58 + Double($0 % 3) })
        let found = AnomalyDetector.detect(days, calendar: cal)
        XCTAssertEqual(found.map(\.metric), [.restingHeartRate])
        XCTAssertEqual(found[0].persistentDays, 2)
        XCTAssertGreaterThan(found[0].zScore, 2)
    }
}

final class ScoringTests: XCTestCase {
    func testScoreRangeCoverageAndExplanations() async throws {
        let a = try await Fixtures.analysis()
        let w = try XCTUnwrap(a.wellness?.score)
        XCTAssertTrue((0...100).contains(w))
        XCTAssertEqual(a.wellness!.coverage, 0.9, accuracy: 0.001)  // no check-in
        XCTAssertEqual(a.wellness!.components.count, 5)
        XCTAssertTrue(a.wellness!.components.allSatisfy { !$0.detail.isEmpty })
    }
    func testCheckInRaisesCoverage() async throws {
        let day = Fixtures.calendar.startOfDay(for: Fixtures.now)
        let a = try await Fixtures.analysis(checkIns: [day: CheckIn(day: day, energy: 5)])
        XCTAssertEqual(a.wellness!.coverage, 1, accuracy: 0.001)
    }
    func testEmptyHistoryIsUnavailable() {
        let c = ScoringContext(days: [], sleep: [], calendar: Fixtures.calendar)
        XCTAssertNil(WellnessScorer.score(on: Fixtures.now, c).score)
        XCTAssertNil(RecoveryEstimator.estimate(on: Fixtures.now, c).score)
        XCTAssertNil(StrainEstimator.estimate(on: Fixtures.now, c).score)
    }
    func testReducedRecoveryScoresLower() async throws {
        let normal = try await Fixtures.analysis()
        let reduced = try await Fixtures.analysis(.reducedRecovery)
        XCTAssertLessThan(reduced.recovery!.score!, normal.recovery!.score! - 15)
        XCTAssertGreaterThan(reduced.strain!.score!, normal.strain!.score!)
    }
    func testSleepGoalAffectsScore() {
        XCTAssertEqual(WellnessScorer.sleepDurationScore(8 * 3600, goalHours: 8), 100)
        XCTAssertLessThan(WellnessScorer.sleepDurationScore(5 * 3600, goalHours: 8), 50)
    }
    func testZones() {
        let z = HeartRateZones(age: 40)
        XCTAssertFalse(z.isUserDefined)
        XCTAssertEqual(z.maximum, 180)
        XCTAssertEqual([60, 95, 130, 175].map { z.zone(for: $0) }, [0, 1, 3, 5])
        XCTAssertTrue(HeartRateZones(age: 40, userMaximum: 190).isUserDefined)
    }
    func testInsightsAvoidDiagnosticLanguage() async throws {
        for profile in SimulationProfile.allCases {
            let text = try await Fixtures.analysis(profile).insights.map { "\($0.title) \($0.detail)" }.joined().lowercased()
            for banned in ["diagnos", "arrhythmia", "emergency", "disease", "heart attack"] { XCTAssertFalse(text.contains(banned), "\(profile): \(banned)") }
        }
    }
}

final class ForecastTests: XCTestCase {
    func testFeaturesUseOnlyThePast() {
        var series: [Double?] = (0..<20).map { Double($0) }
        let weekdays = (0..<20).map { $0 % 7 + 1 }
        let before = Forecaster.features(series, at: 10, weekdays: weekdays)
        series[10] = 999
        series[15] = 999
        XCTAssertEqual(before, Forecaster.features(series, at: 10, weekdays: weekdays))
        XCTAssertNil(Forecaster.features(series, at: 3, weekdays: weekdays))
    }
    func testWeeklyPatternBeatsNaive() {
        let dates = (0..<84).map { Fixtures.calendar.date(byAdding: .day, value: $0, to: Fixtures.date(2026, 3, 1))! }
        let series: [Double?] = dates.map { Fixtures.calendar.component(.weekday, from: $0) == 1 ? 12000 : 5000 }
        let next = Fixtures.calendar.date(byAdding: .day, value: 84, to: Fixtures.date(2026, 3, 1))!
        let p = Forecaster.forecast(name: "s", unit: "steps", series: series, dates: dates, next: next, calendar: Fixtures.calendar)!
        XCTAssertEqual(p.method, .weekday)
        XCTAssertEqual(p.value, 12000, accuracy: 1)
    }
    func testTooLittleHistoryGivesNoForecast() {
        XCTAssertNil(Forecaster.forecast(name: "s", unit: "u", series: [1, 2, 3], dates: [Fixtures.now, Fixtures.now, Fixtures.now], next: Fixtures.now))
    }
    /// Prints the real walk-forward errors on the demo data for the evaluation report.
    func testReportForecastEvaluation() async throws {
        let a = try await Fixtures.analysis()
        XCTAssertEqual(a.forecasts.count, 4)
        for f in a.forecasts {
            for e in f.evaluations {
                print("FORECAST|\(f.name)|\(e.method.rawValue)|\(String(format: "%.2f|%.2f", e.mae, e.rmse))|\(e.count)|\(e.method == f.method ? "selected" : "")")
            }
        }
    }
}
