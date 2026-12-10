import Foundation

/// Deterministic synthetic health records. Never touches HealthKit.
public struct SimulatedHealthDataProvider: HealthDataProvider {
    public var config: SimulationConfig
    public static let watchSource = "Demo Apple Watch"
    public static let phoneSource = "Demo iPhone"

    public init(config: SimulationConfig = SimulationConfig()) { self.config = config }

    public var origin: DataOrigin { .simulated }
    public var isAvailable: Bool { true }
    public func requestAuthorization(for features: Set<HealthFeature>) async throws {}

    public struct Raw: Sendable {
        public var samples: [HealthSample] = []
        public var sleep: [SleepStageRecord] = []
        public var workouts: [WorkoutSummary] = []
    }

    public func load(days: Int, now: Date, calendar: Calendar) async throws -> HealthDataset {
        let clock = calendar.date(byAdding: .day, value: config.dayOffset, to: now) ?? now
        let raw = generate(days: days, now: clock, calendar: calendar)
        let today = calendar.startOfDay(for: clock)
        let sessions = SleepAggregator.sessions(from: raw.sleep, calendar: calendar)
        return HealthDataset(
            days: Aggregator.dailySummaries(raw.samples, days: days, now: clock, calendar: calendar),
            sleep: sessions,
            workouts: raw.workouts.sorted { $0.start > $1.start },
            latest: Aggregator.latest(raw.samples, before: clock),
            todayHeartRate: raw.samples.filter { $0.metric == .heartRate && $0.start >= today },
            ecg: [Self.syntheticECG(date: today.addingTimeInterval(-3600 * 15), heartRate: 64, seed: config.seed)],
            origin: .simulated,
            sourceNames: [Self.watchSource, Self.phoneSource],
            loadedAt: clock)
    }

    public func generate(days: Int, now: Date, calendar: Calendar) -> Raw {
        var raw = Raw()
        let today = calendar.startOfDay(for: now)
        for ago in (0..<days).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -ago, to: today) else { continue }
            generateDay(day, ago: ago, now: now, calendar: calendar, into: &raw)
        }
        raw.samples.removeAll { $0.start > now }
        raw.workouts.removeAll { $0.end > now }
        raw.sleep.removeAll { $0.end > now }
        return raw
    }

    private struct DayPlan {
        var restingHR = 58.0, hrv = 52.0, sleepHours = 7.6, bedMinutes = -40.0
        var steps = 9000.0, workout: (WorkoutKind, Double)?
        var awakenings = 1, drop = Set<HealthMetric>(), dropSleep = false, irregular = false
    }

    /// Profiles shape the most recent days so history stays a normal baseline.
    private func plan(ago: Int, ordinal: Int, weekday: Int, rng: inout SeededGenerator) -> DayPlan {
        var p = DayPlan()
        let weekend = weekday == 1 || weekday == 7
        let wave = sin(Double(ordinal) / 11)
        p.restingHR = rng.normal(58 - wave * 1.2, 1.4)
        p.hrv = max(18, rng.normal(52 + wave * 4, 5))
        p.sleepHours = min(9.5, max(5, rng.normal(weekend ? 8.1 : 7.4, 0.45)))
        p.bedMinutes = rng.normal(weekend ? -10 : -50, 22)
        p.steps = max(1500, rng.normal(weekend ? 10500 : 8600, 1700))
        p.awakenings = Int(rng.uniform(0, 3))
        if rng.chance(weekend ? 0.7 : 0.4) {
            let kinds: [WorkoutKind] = [.outdoorRun, .cycling, .strength, .yoga, .outdoorWalk, .hiit]
            p.workout = (kinds[Int(rng.uniform(0, Double(kinds.count)))], rng.uniform(25, 55))
        }

        let recent = ago < 3
        switch config.profile {
        case .typical: break
        case .sedentary: if recent { p.steps = rng.uniform(1500, 2800); p.workout = nil }
        case .athlete: if ago < 5 { p.workout = (ago % 2 == 0 ? .outdoorRun : .strength, rng.uniform(70, 95)); p.steps *= 1.25 }
        case .poorSleep: if ago == 0 { p.sleepHours = 4.3; p.bedMinutes = 105; p.hrv *= 0.85 }
        case .reducedRecovery: if recent { p.sleepHours = 5.4; p.hrv *= 0.7; p.restingHR += 7; p.workout = (.hiit, 60) }
        case .elevatedRestingHR: if recent { p.restingHR += 10 }
        case .reducedHRV: if recent { p.hrv *= 0.6 }
        case .highActivity: if recent { p.steps = rng.uniform(19000, 24000); p.workout = (.hiking, 100) }
        case .missingData:
            if recent { p.drop = [.hrvSDNN, .oxygenSaturation, .wristTemperature, .respiratoryRate]; p.dropSleep = ago == 0 }
            else if rng.chance(0.2) { p.drop = [.hrvSDNN, .restingHeartRate] }
        case .irregularSampling: p.irregular = true
        case .longRun: if ago == 0 { p.workout = (.outdoorRun, 118); p.steps += 19000 }
        case .interruptedSleep: if recent { p.awakenings = 7; p.sleepHours = 6.2 }
        }
        if config.simulateMissingData && ago < 3 {
            p.drop.formUnion([.hrvSDNN, .restingHeartRate, .oxygenSaturation]); p.dropSleep = true
        }
        if let hours = config.sleepOverrides[-ago] { p.sleepHours = hours; p.dropSleep = false }
        if ago == 0 { p.steps *= config.activityScale }
        return p
    }

    private func generateDay(_ day: Date, ago: Int, now: Date, calendar: Calendar, into raw: inout Raw) {
        // Seeded by absolute day number, so advancing the clock never rewrites history.
        let ordinal = calendar.ordinality(of: .day, in: .era, for: day) ?? 0
        var rng = SeededGenerator(seed: config.seed &+ UInt64(ordinal) &* 0x1000_0000_01B3)
        let p = plan(ago: ago, ordinal: ordinal, weekday: calendar.component(.weekday, from: day), rng: &rng)
        // The demo's "today" is shown as a finished morning even when launched just after midnight.
        let watch = Self.watchSource
        func at(_ minutes: Double) -> Date { day.addingTimeInterval(minutes * 60) }
        func add(_ m: HealthMetric, _ v: Double, _ start: Date, _ end: Date? = nil, source: String = Self.watchSource) {
            guard !p.drop.contains(m) else { return }
            raw.samples.append(HealthSample(id: Self.uuid(&rng), metric: m, value: v, start: start, end: end, source: source))
        }

        // Sleep for the night ending on this day.
        var wakeMinutes = 400.0
        if !p.dropSleep {
            var t = at(p.bedMinutes)
            let bedStart = t
            var remaining = p.sleepHours * 3600
            var cycle = 0
            var wakesLeft = p.awakenings
            func push(_ stage: SleepStage, _ seconds: Double) {
                raw.sleep.append(SleepStageRecord(stage: stage, start: t, end: t.addingTimeInterval(seconds), source: watch))
                t = t.addingTimeInterval(seconds)
            }
            push(.awake, rng.uniform(300, 900))
            while remaining > 60 {
                let deepShare = max(0.04, 0.3 - Double(cycle) * 0.07)
                let remShare = min(0.35, 0.1 + Double(cycle) * 0.07)
                for (stage, share) in [(SleepStage.core, 1 - deepShare - remShare), (.deep, deepShare), (.rem, remShare)] {
                    let length = min(remaining, 5400 * share * rng.uniform(0.85, 1.15))
                    guard length > 60 else { continue }
                    push(stage, length)
                    remaining -= length
                }
                if wakesLeft > 0 && remaining > 600 { push(.awake, rng.uniform(150, 600)); wakesLeft -= 1 }
                cycle += 1
                if cycle > 10 { break }
            }
            raw.sleep.append(SleepStageRecord(stage: .inBed, start: bedStart.addingTimeInterval(-300), end: t.addingTimeInterval(240), source: Self.phoneSource))
            wakeMinutes = t.timeIntervalSince(day) / 60
            for h in stride(from: 1.0, to: min(p.sleepHours, 8), by: 1) {
                add(.respiratoryRate, rng.normal(14.4, 0.5), at(p.bedMinutes + h * 60))
                if Int(h) % 2 == 0 { add(.oxygenSaturation, min(100, rng.normal(96.8, 0.8)), at(p.bedMinutes + h * 60)) }
            }
            add(.wristTemperature, rng.normal(35.6, 0.12), at(max(0, wakeMinutes - 60)))
        }

        // Workout, early evening.
        var workoutRange: Range<Double>?
        if let (kind, minutes) = p.workout {
            let startMinute = config.profile == .longRun && ago == 0 ? max(wakeMinutes + 20, 420) : rng.uniform(1020, 1140)
            workoutRange = startMinute..<(startMinute + minutes)
            let intensity = kind == .yoga ? 100.0 : kind == .outdoorWalk ? 108 : kind == .hiit ? 156 : 143
            let timeline = (0..<Int(minutes)).map { i in
                Stats.clamp(intensity + config.heartRateOffset - max(0, 6 - Double(i)) * 7 + rng.normal(0, 5), 70, 190)
            }
            let zones = HeartRateZones(age: 35)
            var zoneSeconds = [Double](repeating: 0, count: 5)
            for bpm in timeline where zones.zone(for: bpm) > 0 { zoneSeconds[zones.zone(for: bpm) - 1] += 60 }
            let distance: Double? = kind.tracksDistance ? minutes * (kind == .cycling ? 360 : kind == .outdoorRun ? 165 : 80) : nil
            raw.workouts.append(WorkoutSummary(
                id: Self.uuid(&rng), kind: kind, start: at(startMinute), end: at(startMinute + minutes), duration: minutes * 60,
                activeEnergy: minutes * (intensity - 60) / 10, distance: distance, averageHeartRate: Stats.mean(timeline),
                maxHeartRate: timeline.max(), zoneSeconds: zoneSeconds, heartRateTimeline: timeline, isSimulated: true))
            if at(startMinute + minutes) <= now {
                add(.heartRateRecovery, rng.normal(31, 4), at(startMinute + minutes + 1))
            }
        }

        // Heart rate through the day.
        var minute = 0.0
        while minute < 1440 {
            let step = p.irregular ? rng.uniform(2, 55) : 6
            var bpm: Double
            if minute < wakeMinutes { bpm = rng.normal(p.restingHR - 4, 2.5) }
            else if let w = workoutRange, w.contains(minute) { bpm = rng.normal(145, 9) }
            else { bpm = rng.normal(p.restingHR + 16, 7) }
            bpm += config.heartRateOffset
            add(.heartRate, Stats.clamp(bpm, 40, 195), at(minute))
            minute += step
        }

        add(.restingHeartRate, p.restingHR + config.heartRateOffset, at(min(wakeMinutes + 5, 720)))
        let hrvCount = p.irregular ? Int(rng.uniform(0, 3)) : 4
        for i in 0..<hrvCount { add(.hrvSDNN, max(10, rng.normal(p.hrv, 3)), at(60 + Double(i) * 120)) }
        add(.walkingHeartRate, rng.normal(p.restingHR + 38, 4), at(780))
        if ordinal % 3 == 0 { add(.vo2Max, 42 + sin(Double(ordinal) / 25) * 1.5 + rng.normal(0, 0.3), at(1150)) }

        // Hourly activity. The phone records an overlapping share to exercise deduplication.
        let weights: [Double] = [2, 5, 7, 6, 5, 8, 9, 6, 5, 6, 9, 12, 9, 6, 3, 2]
        let totalWeight = weights.reduce(0, +)
        for (i, w) in weights.enumerated() {
            let start = at(Double(7 + i) * 60), end = at(Double(8 + i) * 60)
            guard end <= now else { continue }
            let steps = (p.steps * w / totalWeight).rounded()
            add(.steps, steps, start, end)
            add(.steps, (steps * 0.7).rounded(), start, end, source: Self.phoneSource)
            add(.distance, steps * 0.74, start, end)
            add(.activeEnergy, steps * 0.038, start, end)
            add(.basalEnergy, 68, start, end)
            // Brisk walking counts as exercise, spread through the day like the steps.
            add(.exerciseMinutes, max(0, p.steps - 6000) / 450 * w / totalWeight, start, end)
            if i % 2 == 0 { add(.standMinutes, rng.uniform(2, 14), start, end) }
            if rng.chance(0.4) { add(.flights, Double(Int(rng.uniform(1, 4))), start, end) }
        }
        add(.walkingSpeed, rng.normal(1.32, 0.07), at(760))
        add(.stepLength, rng.normal(74, 2), at(760))
        if let w = workoutRange, at(w.upperBound) <= now {
            add(.exerciseMinutes, w.upperBound - w.lowerBound, at(w.lowerBound), at(w.upperBound))
            add(.activeEnergy, (w.upperBound - w.lowerBound) * 8, at(w.lowerBound), at(w.upperBound))
        }
        if rng.chance(0.35) { add(.mindfulMinutes, Double(Int(rng.uniform(3, 11))), at(1260), at(1268)) }
        if ordinal % 7 == 0 {
            add(.bodyMass, rng.normal(72, 0.3), at(430), source: "Demo Scale")
            add(.systolicPressure, rng.normal(117, 4), at(435), source: "Demo Cuff")
            add(.diastolicPressure, rng.normal(75, 3), at(435), source: "Demo Cuff")
        }
    }

    static func uuid(_ rng: inout SeededGenerator) -> UUID {
        let a = rng.next(), b = rng.next()
        func byte(_ v: UInt64, _ i: Int) -> UInt8 { UInt8(truncatingIfNeeded: v >> (i * 8)) }
        return UUID(uuid: (byte(a, 0), byte(a, 1), byte(a, 2), byte(a, 3), byte(a, 4), byte(a, 5), byte(a, 6), byte(a, 7),
                           byte(b, 0), byte(b, 1), byte(b, 2), byte(b, 3), byte(b, 4), byte(b, 5), byte(b, 6), byte(b, 7)))
    }

    /// An illustrative PQRST shape built from Gaussians. Not a physiological recording.
    public static func syntheticECG(date: Date, heartRate: Double, seed: UInt64) -> ECGRecording {
        var rng = SeededGenerator(seed: seed ^ 0xEC6)
        let hz = 256.0, duration = 30.0
        let beat = 60 / heartRate
        let waves: [(offset: Double, width: Double, height: Double)] = [
            (0.18, 0.025, 0.12), (0.34, 0.010, -0.14), (0.37, 0.012, 1.1), (0.40, 0.010, -0.25), (0.62, 0.045, 0.30)]
        let values = (0..<Int(hz * duration)).map { i -> Double in
            let phase = (Double(i) / hz).truncatingRemainder(dividingBy: beat)
            let v = waves.reduce(0.0) { $0 + $1.height * exp(-pow((phase - $1.offset) / $1.width, 2) / 2) }
            return v + rng.normal(0, 0.012)
        }
        return ECGRecording(id: uuid(&rng), date: date, duration: duration, averageHeartRate: heartRate, samplingFrequency: hz,
                            millivolts: values, sourceClassification: "None (synthetic waveform)", source: "Demo generator", isSynthetic: true)
    }
}

/// Small fixed dataset for SwiftUI previews and widget placeholders.
public struct PreviewHealthDataProvider: HealthDataProvider {
    public init() {}
    public var origin: DataOrigin { .simulated }
    public var isAvailable: Bool { true }
    public func requestAuthorization(for features: Set<HealthFeature>) async throws {}
    public func load(days: Int, now: Date, calendar: Calendar) async throws -> HealthDataset {
        try await SimulatedHealthDataProvider().load(days: min(days, 30), now: now, calendar: calendar)
    }
}
