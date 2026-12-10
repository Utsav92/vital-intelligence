import XCTest
@testable import VitalCore

final class SimulationTests: XCTestCase {
    func testDeterministic() async throws {
        let a = try await Fixtures.dataset(), b = try await Fixtures.dataset()
        XCTAssertEqual(a.days, b.days)
        XCTAssertEqual(a.sleep, b.sleep)
        XCTAssertEqual(a.workouts, b.workouts)
        XCTAssertEqual(a.ecg, b.ecg)
    }
    func testNinetyDaysAndSimulatedOrigin() async throws {
        let d = try await Fixtures.dataset()
        XCTAssertEqual(d.days.count, 90)
        XCTAssertGreaterThanOrEqual(d.sleep.count, 89)
        XCTAssertEqual(d.origin, .simulated)
        XCTAssertTrue(d.workouts.allSatisfy(\.isSimulated))
        XCTAssertTrue(d.ecg.allSatisfy(\.isSynthetic))
        XCTAssertTrue(d.sourceNames.allSatisfy { $0.hasPrefix("Demo") })
        XCTAssertTrue(d.days.allSatisfy { ($0[.steps] ?? 0) < 40000 })
    }
    func testAdvancingClockKeepsHistory() async throws {
        var config = SimulationConfig()
        let before = try await SimulatedHealthDataProvider(config: config).load(days: 90, now: Fixtures.now, calendar: Fixtures.calendar)
        config.dayOffset = 5
        let after = try await SimulatedHealthDataProvider(config: config).load(days: 90, now: Fixtures.now, calendar: Fixtures.calendar)
        let day = before.days[50].day
        XCTAssertEqual(before.days[50], after.days.first { $0.day == day })
    }
    func testProfiles() async throws {
        let typical = try await Fixtures.dataset()
        let sedentary = try await Fixtures.dataset(.sedentary)
        XCTAssertLessThan(sedentary.days.last![.steps]!, typical.days.last![.steps]!)
        let poor = try await Fixtures.dataset(.poorSleep)
        XCTAssertLessThan(poor.sleep.last!.totalSleep, 5 * 3600)
        let missing = try await Fixtures.dataset(.missingData)
        XCTAssertNil(missing.days.last![.hrvSDNN])
        XCTAssertNotEqual(missing.sleep.last?.night, Fixtures.calendar.startOfDay(for: Fixtures.now))
        let broken = try await Fixtures.dataset(.interruptedSleep)
        XCTAssertGreaterThanOrEqual(broken.sleep.last!.awakenings!, 4)
        let run = try await Fixtures.dataset(.longRun)
        XCTAssertEqual(run.workouts.first?.kind, .outdoorRun)
        XCTAssertGreaterThan(run.workouts.first!.duration, 6000)
        let hr = try await Fixtures.analysis(.elevatedRestingHR)
        XCTAssertTrue(hr.deviations.contains { $0.metric == .restingHeartRate && $0.zScore > 0 })
        let hrv = try await Fixtures.analysis(.reducedHRV)
        XCTAssertTrue(hrv.deviations.contains { $0.metric == .hrvSDNN && $0.zScore < 0 })
    }
    func testNothingGeneratedInTheFuture() async throws {
        let d = try await Fixtures.dataset()
        XCTAssertTrue(d.latest.values.allSatisfy { $0.start <= Fixtures.now })
        XCTAssertTrue(d.workouts.allSatisfy { $0.end <= Fixtures.now })
    }
}

final class WorkoutTests: XCTestCase {
    func testIllegalTransitionsRejected() {
        XCTAssertNil(WorkoutStateMachine.next(.idle, .pause))
        XCTAssertNil(WorkoutStateMachine.next(.running, .save))
        XCTAssertNil(WorkoutStateMachine.next(.saved, .save))
        XCTAssertEqual(WorkoutStateMachine.next(.paused, .end), .ended)
    }
    @MainActor func testSimulatedLifecycle() async {
        let c = SimulatedWorkoutController()
        await c.start(.outdoorRun)
        for _ in 0..<60 { c.tick() }
        let elapsed = c.metrics.elapsed
        c.pause()
        c.tick()
        XCTAssertEqual(c.metrics.elapsed, elapsed, "paused time must not count")
        c.resume()
        c.tick()
        XCTAssertEqual(c.metrics.elapsed, elapsed + 1)
        await c.end()
        let summary = await c.save()
        XCTAssertEqual(summary?.isSimulated, true)
        XCTAssertGreaterThan(summary!.distance!, 100)
        XCTAssertEqual(c.phase, .saved)
        let again = await c.save()
        XCTAssertNil(again)
        c.reset()
        XCTAssertEqual(c.phase, .idle)
    }
}

final class PrivacyBoundaryTests: XCTestCase {
    @MainActor func testStoresStaySeparate() {
        let demo = LocalStore(space: .demo, inMemory: true)
        let personal = LocalStore(space: .personal, inMemory: true)
        let fake = WorkoutSummary(kind: .yoga, start: .now, end: .now, duration: 1, isSimulated: true)
        XCTAssertTrue(demo.save(fake))
        XCTAssertFalse(personal.save(fake), "synthetic workouts must never enter the personal store")
        XCTAssertTrue(personal.workouts().isEmpty)
        let real = WorkoutSummary(kind: .yoga, start: .now, end: .now, duration: 1, isSimulated: false)
        XCTAssertFalse(demo.save(real))
    }
    @MainActor func testDeleteAll() {
        let store = LocalStore(space: .demo, inMemory: true)
        store.addJournal("note", mood: 3)
        store.save(CheckIn(day: Fixtures.now))
        store.addBreathing(seconds: 60)
        store.deleteAll()
        XCTAssertTrue(store.journal().isEmpty)
        XCTAssertTrue(store.checkIns().isEmpty)
        XCTAssertTrue(store.breathingSessions().isEmpty)
    }
    func testWidgetRedaction() async throws {
        let data = try await Fixtures.dataset()
        let analysis = try await Fixtures.analysis()
        var real = data
        real.origin = .historical
        let hidden = analysis.widgetSnapshot(real, settings: AppSettings())
        XCTAssertTrue(hidden.valuesHidden)
        XCTAssertNil(hidden.heartRate)
        XCTAssertNil(hidden.wellness)
        XCTAssertTrue(hidden.weekSleepHours.isEmpty)
        var opted = AppSettings()
        opted.showRealValuesOnWidgets = true
        XCTAssertNotNil(analysis.widgetSnapshot(real, settings: opted).heartRate)
    }
    func testSyncPayloadCarriesNoSamples() throws {
        let payload = SyncPayload(settings: SharedSettings(demoMode: true), summary: .init(wellness: 70, recovery: 60, isDemo: true, day: .now))
        XCTAssertLessThan(try JSONEncoder().encode(payload).count, 1500)
    }
    func testDemoModeUsesRulesForRealData() {
        let f = PatternFeatures(restingHRDeviation: 0, hrvDeviation: 0, sleepHours: 7.5, bedtimeVariability: 20, activityRatio: 1, workoutMinutes: 20, energy: 3)
        XCTAssertFalse(PatternRecognizer.recognize(f, demoData: false).usedModel)
    }
}

final class ModelTests: XCTestCase {
    func testBundledModelPredictsAndReportsLatency() throws {
        XCTAssertTrue(PatternRecognizer.isModelBundled)
        let cases: [(PatternFeatures, String)] = [
            (.init(restingHRDeviation: 0, hrvDeviation: 0, sleepHours: 7.6, bedtimeVariability: 25, activityRatio: 1, workoutMinutes: 25, energy: 3), "Balanced"),
            (.init(restingHRDeviation: 0, hrvDeviation: 0, sleepHours: 4.5, bedtimeVariability: 25, activityRatio: 1, workoutMinutes: 25, energy: 2), "Short on sleep"),
            (.init(restingHRDeviation: 2.6, hrvDeviation: -2.2, sleepHours: 7, bedtimeVariability: 25, activityRatio: 1, workoutMinutes: 25, energy: 2), "Under-recovered"),
        ]
        for (features, expected) in cases {
            let r = PatternRecognizer.recognize(features, demoData: true)
            XCTAssertTrue(r.usedModel, r.note)
            XCTAssertEqual(r.label, expected)
            print("LATENCY_MS \(r.inferenceMilliseconds ?? -1)")
        }
    }
}

final class ConnectivityTests: XCTestCase {
    func testInboxRules() {
        var inbox = SyncInbox()
        let first = SyncPayload(sentAt: Date(timeIntervalSince1970: 100), settings: SharedSettings(demoMode: true))
        XCTAssertEqual(inbox.receive(SyncInbox.encode(first)).0, .accepted)
        XCTAssertEqual(inbox.receive(SyncInbox.encode(first)).0, .duplicate)
        let older = SyncPayload(sentAt: Date(timeIntervalSince1970: 50), settings: SharedSettings(demoMode: false))
        XCTAssertEqual(inbox.receive(SyncInbox.encode(older)).0, .stale)
        var future = SyncInbox.encode(SyncPayload())
        future["v"] = 99
        XCTAssertEqual(inbox.receive(future).0, .versionMismatch)
        XCTAssertEqual(inbox.receive(["junk": 1]).0, .malformed)
    }
    @MainActor func testLoopbackSyncsSettingsAndDefersWhenUnreachable() async {
        let phoneLink = LoopbackTransport(), watchLink = LoopbackTransport()
        phoneLink.peer = watchLink
        watchLink.peer = phoneLink
        func model(_ link: LoopbackTransport) -> AppModel {
            let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
            return AppModel(settingsStore: SettingsStore(defaults: defaults), transport: link, inMemory: true) { $0.shared.demoMode = true }
        }
        let phone = model(phoneLink), watch = model(watchLink)
        phone.update { $0.shared.goals.steps = 12345 }
        XCTAssertEqual(watch.settings.shared.goals.steps, 12345)
        phoneLink.isReachable = false
        phone.update { $0.shared.goals.steps = 9999 }
        XCTAssertEqual(watch.settings.shared.goals.steps, 12345)
        phoneLink.reconnect()
        XCTAssertEqual(watch.settings.shared.goals.steps, 9999)
    }
}

final class ReminderTests: XCTestCase {
    func testQuietHoursAndFrequency() {
        var quiet = QuietHours()
        XCTAssertTrue(quiet.contains(hour: 23))
        XCTAssertTrue(quiet.contains(hour: 3))
        XCTAssertFalse(quiet.contains(hour: 12))
        var list = Reminder.defaults.map { r -> Reminder in var r = r; r.enabled = true; return r }
        list[list.firstIndex { $0.category == .activity }!].hour = 23
        let planned = ReminderPlanner.plan(list, quiet: quiet)
        XCTAssertFalse(planned.contains { $0.category == .activity })
        XCTAssertTrue(planned.contains { $0.category == .bedtime })
        XCTAssertEqual(planned.filter { $0.category == .workout }.count, 5)
        XCTAssertEqual(planned.filter { $0.category == .weeklySummary }.map(\.weekday), [1])
        quiet.enabled = false
        XCTAssertTrue(ReminderPlanner.plan(list, quiet: quiet).contains { $0.category == .activity })
        XCTAssertTrue(ReminderPlanner.plan(Reminder.defaults, quiet: quiet).isEmpty)
    }
    func testBreathingPhases() {
        let p = BreathingPattern()
        XCTAssertEqual(p.position(at: 1).phase, .inhale)
        XCTAssertEqual(p.position(at: 5).phase, .exhale)
        XCTAssertEqual(p.position(at: 12).phase, .inhale)
    }
}

final class ExportTests: XCTestCase {
    func testExportIsValidJSONAndLabelled() async throws {
        let d = try await Fixtures.dataset()
        let data = try DataExport(exportedAt: .now, isDemoData: true, days: d.days, workouts: d.workouts, checkIns: [], journal: []).json()
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["isDemoData"] as? Bool, true)
        let days = try XCTUnwrap(object["days"] as? [[String: Any]])
        XCTAssertNotNil(days.last?["values"] as? [String: Any], "metrics should export as keyed names")
    }
}
