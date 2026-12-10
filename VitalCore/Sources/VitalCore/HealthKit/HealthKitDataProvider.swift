#if canImport(HealthKit) && !os(macOS)
import HealthKit

extension HealthMetric {
    var quantityIdentifier: HKQuantityTypeIdentifier? {
        switch self {
        case .heartRate: .heartRate
        case .restingHeartRate: .restingHeartRate
        case .walkingHeartRate: .walkingHeartRateAverage
        case .hrvSDNN: .heartRateVariabilitySDNN
        case .heartRateRecovery: .heartRateRecoveryOneMinute
        case .vo2Max: .vo2Max
        case .steps: .stepCount
        case .distance: .distanceWalkingRunning
        case .activeEnergy: .activeEnergyBurned
        case .basalEnergy: .basalEnergyBurned
        case .exerciseMinutes: .appleExerciseTime
        case .standMinutes: .appleStandTime
        case .flights: .flightsClimbed
        case .walkingSpeed: .walkingSpeed
        case .stepLength: .walkingStepLength
        case .respiratoryRate: .respiratoryRate
        case .oxygenSaturation: .oxygenSaturation
        case .wristTemperature: .appleSleepingWristTemperature
        case .bodyTemperature: .bodyTemperature
        case .bodyMass: .bodyMass
        case .systolicPressure: .bloodPressureSystolic
        case .diastolicPressure: .bloodPressureDiastolic
        case .bloodGlucose: .bloodGlucose
        case .mindfulMinutes: nil
        }
    }

    var hkUnit: HKUnit {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        return switch self {
        case .heartRate, .restingHeartRate, .walkingHeartRate, .heartRateRecovery, .respiratoryRate: perMinute
        case .hrvSDNN: .secondUnit(with: .milli)
        case .vo2Max: HKUnit(from: "ml/kg*min")
        case .steps, .flights: .count()
        case .distance: .meter()
        case .activeEnergy, .basalEnergy: .kilocalorie()
        case .exerciseMinutes, .standMinutes, .mindfulMinutes: .minute()
        case .walkingSpeed: .meter().unitDivided(by: .second())
        case .stepLength: .meterUnit(with: .centi)
        case .oxygenSaturation: .percent()
        case .wristTemperature, .bodyTemperature: .degreeCelsius()
        case .bodyMass: .gramUnit(with: .kilo)
        case .systolicPressure, .diastolicPressure: .millimeterOfMercury()
        case .bloodGlucose: HKUnit(from: "mg/dL")
        }
    }

    var feature: HealthFeature {
        switch category {
        case .heart: requiresExternalSource ? .body : .heart
        case .activity: .activity
        case .respiratory: .respiratory
        case .body: .body
        case .sleep, .recovery, .mindfulness: .sleep
        }
    }

    func canonical(_ quantity: HKQuantity) -> Double {
        let v = quantity.doubleValue(for: hkUnit)
        return self == .oxygenSaturation ? UnitConversion.percent(fromSaturation: v) : v
    }
}

/// Reads real HealthKit records. Read access cannot be detected, so an empty result is reported
/// as "no data", never as "denied".
public final class HealthKitDataProvider: HealthDataProvider {
    public let store = HKHealthStore()
    public init() {}

    public var origin: DataOrigin { .historical }
    public var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    public static func readTypes(for features: Set<HealthFeature>) -> Set<HKObjectType> {
        var types = Set<HKObjectType>()
        for m in HealthMetric.allCases where features.contains(m.feature) {
            if let id = m.quantityIdentifier { types.insert(HKQuantityType(id)) }
        }
        if features.contains(.sleep) {
            types.insert(HKCategoryType(.sleepAnalysis))
            types.insert(HKCategoryType(.mindfulSession))
        }
        if features.contains(.activity) {
            types.insert(HKObjectType.workoutType())
            types.insert(HKObjectType.activitySummaryType())
        }
        if features.contains(.ecg) { types.insert(HKObjectType.electrocardiogramType()) }
        return types
    }

    public func requestAuthorization(for features: Set<HealthFeature>) async throws {
        guard isAvailable else { throw HealthDataError.unavailable }
        try await store.requestAuthorization(toShare: [], read: Self.readTypes(for: features))
    }

    public func load(days: Int, now: Date, calendar: Calendar) async throws -> HealthDataset {
        guard isAvailable else { throw HealthDataError.unavailable }
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: today) else { throw HealthDataError.queryFailed("dates") }
        var dataset = HealthDataset(origin: .historical, loadedAt: now)
        var byDay: [Date: DailyHealthSummary] = [:]
        for offset in 0..<days {
            if let d = calendar.date(byAdding: .day, value: offset, to: start) { byDay[d] = DailyHealthSummary(day: d) }
        }
        var sources = Set<String>()

        // One statistics-collection query per metric. HealthKit merges overlapping sources itself,
        // which is what prevents steps being counted twice.
        await withTaskGroup(of: (HealthMetric, [(Date, Double, Double?, Double?)]?, HealthSample?).self) { group in
            for metric in HealthMetric.allCases where metric.quantityIdentifier != nil {
                group.addTask { [self] in
                    do {
                        async let stats = statistics(metric, from: start, to: now, anchor: today, calendar: calendar)
                        async let last = latest(metric, from: start, to: now)
                        return try await (metric, stats, last)
                    } catch let error as HKError where error.code == .errorNoData {
                        return (metric, [], nil)
                    } catch {
                        return (metric, nil, nil)
                    }
                }
            }
            for await (metric, rows, last) in group {
                guard let rows else { dataset.failures.append(metric.title); continue }
                for (date, value, lo, hi) in rows {
                    let day = calendar.startOfDay(for: date)
                    byDay[day]?.values[metric] = value
                    byDay[day]?.sampleCounts[metric] = 1
                    if metric == .heartRate { byDay[day]?.heartRateMin = lo; byDay[day]?.heartRateMax = hi }
                }
                if let last { dataset.latest[metric] = last; sources.insert(last.source) }
            }
        }

        do {
            let window = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-86400), end: now)
            let sleepSamples = try await HKSampleQueryDescriptor(
                predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: window)],
                sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
            let records = sleepSamples.compactMap { s -> SleepStageRecord? in
                guard let value = HKCategoryValueSleepAnalysis(rawValue: s.value) else { return nil }
                let stage: SleepStage = switch value {
                case .inBed: .inBed
                case .awake: .awake
                case .asleepCore: .core
                case .asleepDeep: .deep
                case .asleepREM: .rem
                default: .asleep
                }
                return SleepStageRecord(stage: stage, start: s.startDate, end: s.endDate, source: s.sourceRevision.source.name)
            }
            sources.formUnion(records.map(\.source))
            dataset.sleep = SleepAggregator.sessions(from: records, calendar: calendar)
        } catch { dataset.failures.append("Sleep") }

        do {
            let mindful = try await HKSampleQueryDescriptor(
                predicates: [.categorySample(type: HKCategoryType(.mindfulSession), predicate: HKQuery.predicateForSamples(withStart: start, end: now))],
                sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
            for s in mindful {
                byDay[calendar.startOfDay(for: s.startDate)]?.values[.mindfulMinutes, default: 0] += s.endDate.timeIntervalSince(s.startDate) / 60
            }
        } catch { dataset.failures.append("Mindful minutes") }

        do { dataset.workouts = try await workouts(from: start, to: now) } catch { dataset.failures.append("Workouts") }

        do {
            let predicate = HKQuery.predicateForSamples(withStart: today, end: now)
            let beats = try await HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: predicate)],
                sortDescriptors: [SortDescriptor(\.startDate)], limit: 2000).result(for: store)
            dataset.todayHeartRate = beats.map { sample($0, .heartRate) }
        } catch { dataset.failures.append("Today's heart rate") }

        do { dataset.ecg = try await electrocardiograms(limit: 5) } catch { dataset.failures.append("ECG") }

        dataset.days = byDay.values.sorted { $0.day < $1.day }
        dataset.sourceNames = sources.sorted()
        return dataset
    }

    private func sample(_ s: HKQuantitySample, _ metric: HealthMetric) -> HealthSample {
        HealthSample(id: s.uuid, metric: metric, value: metric.canonical(s.quantity), start: s.startDate, end: s.endDate,
                     source: s.sourceRevision.source.name)
    }

    private func statistics(_ metric: HealthMetric, from: Date, to: Date, anchor: Date, calendar: Calendar) async throws -> [(Date, Double, Double?, Double?)] {
        guard let id = metric.quantityIdentifier else { return [] }
        let options: HKStatisticsOptions = switch metric.aggregation {
        case .sum: .cumulativeSum
        case .average: metric == .heartRate ? [.discreteAverage, .discreteMin, .discreteMax] : .discreteAverage
        case .latest: .mostRecent
        }
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: from, end: to)),
            options: options, anchorDate: anchor, intervalComponents: DateComponents(day: 1))
        let collection = try await descriptor.result(for: store)
        return collection.statistics().compactMap { s in
            let q = switch metric.aggregation {
            case .sum: s.sumQuantity()
            case .average: s.averageQuantity()
            case .latest: s.mostRecentQuantity()
            }
            guard let q else { return nil }
            return (s.startDate, metric.canonical(q), s.minimumQuantity().map(metric.canonical), s.maximumQuantity().map(metric.canonical))
        }
    }

    private func latest(_ metric: HealthMetric, from: Date, to: Date) async throws -> HealthSample? {
        guard let id = metric.quantityIdentifier else { return nil }
        let result = try await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: from, end: to))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1).result(for: store)
        return result.first.map { sample($0, metric) }
    }

    private func workouts(from: Date, to: Date) async throws -> [WorkoutSummary] {
        let list = try await HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: from, end: to))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 100).result(for: store)
        return list.map { w in
            let hr = w.statistics(for: HKQuantityType(.heartRate))
            let distance = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()
                ?? w.statistics(for: HKQuantityType(.distanceCycling))?.sumQuantity()
            return WorkoutSummary(
                id: w.uuid, kind: WorkoutKind(w.workoutActivityType, indoor: w.metadata?[HKMetadataKeyIndoorWorkout] as? Bool ?? false),
                start: w.startDate, end: w.endDate, duration: w.duration,
                activeEnergy: w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                distance: distance?.doubleValue(for: .meter()),
                averageHeartRate: hr?.averageQuantity().map(HealthMetric.heartRate.canonical),
                maxHeartRate: hr?.maximumQuantity().map(HealthMetric.heartRate.canonical),
                isSimulated: false)
        }
    }

    private func electrocardiograms(limit: Int) async throws -> [ECGRecording] {
        let list = try await HKSampleQueryDescriptor(
            predicates: [.electrocardiogram()],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: limit).result(for: store)
        var out: [ECGRecording] = []
        for ecg in list {
            var volts: [Double] = []
            for try await measurement in HKElectrocardiogramQueryDescriptor(ecg).results(for: store) {
                if let v = measurement.quantity(for: .appleWatchSimilarToLeadI) { volts.append(v.doubleValue(for: .voltUnit(with: .milli))) }
            }
            let classification = switch ecg.classification {
            case .sinusRhythm: "Sinus rhythm"
            case .atrialFibrillation: "Atrial fibrillation"
            case .inconclusiveLowHeartRate: "Inconclusive: low heart rate"
            case .inconclusiveHighHeartRate: "Inconclusive: high heart rate"
            case .inconclusivePoorReading: "Inconclusive: poor recording"
            case .inconclusiveOther: "Inconclusive"
            default: "Not set"
            }
            out.append(ECGRecording(
                id: ecg.uuid, date: ecg.startDate, duration: ecg.endDate.timeIntervalSince(ecg.startDate),
                averageHeartRate: ecg.averageHeartRate.map(HealthMetric.heartRate.canonical),
                samplingFrequency: ecg.samplingFrequency?.doubleValue(for: .hertz()) ?? 512,
                millivolts: volts, sourceClassification: classification, source: ecg.sourceRevision.source.name, isSynthetic: false))
        }
        return out
    }

    /// Today's Move/Exercise/Stand as Apple records them. Read-only.
    public func activitySummary(now: Date = .now, calendar: Calendar = .current) async throws -> HKActivitySummary? {
        var comps = calendar.dateComponents([.era, .year, .month, .day], from: now)
        comps.calendar = calendar
        return try await HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: comps)).result(for: store).first
    }

    /// Watches for new samples and asks the app to reload. Background delivery is hourly at most.
    public func observeChanges(_ onChange: @escaping @Sendable () -> Void) {
        guard isAvailable else { return }
        for type in [HKQuantityType(.heartRate), HKQuantityType(.stepCount), HKQuantityType(.heartRateVariabilitySDNN)] {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                if error == nil { onChange() }
                completion()
            }
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in }
        }
    }

    /// Incremental read using an anchor; returns the new anchor to persist.
    public func newHeartRateSamples(since anchor: HKQueryAnchor?) async throws -> (added: [HealthSample], deleted: Int, anchor: HKQueryAnchor) {
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.heartRate))], anchor: anchor, limit: 500)
        let result = try await descriptor.result(for: store)
        return (result.addedSamples.map { sample($0, .heartRate) }, result.deletedObjects.count, result.newAnchor)
    }
}

extension WorkoutKind {
    public var activityType: HKWorkoutActivityType {
        switch self {
        case .outdoorWalk, .indoorWalk: .walking
        case .outdoorRun, .indoorRun: .running
        case .cycling: .cycling
        case .strength: .traditionalStrengthTraining
        case .yoga: .yoga
        case .hiking: .hiking
        case .functional: .functionalStrengthTraining
        case .hiit: .highIntensityIntervalTraining
        case .other: .other
        }
    }
    public var isIndoor: Bool { self == .indoorWalk || self == .indoorRun || self == .strength || self == .yoga }

    init(_ type: HKWorkoutActivityType, indoor: Bool) {
        self = switch type {
        case .walking: indoor ? .indoorWalk : .outdoorWalk
        case .running: indoor ? .indoorRun : .outdoorRun
        case .cycling: .cycling
        case .traditionalStrengthTraining: .strength
        case .yoga: .yoga
        case .hiking: .hiking
        case .functionalStrengthTraining: .functional
        case .highIntensityIntervalTraining: .hiit
        default: .other
        }
    }
}
#endif
