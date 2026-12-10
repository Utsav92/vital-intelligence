import XCTest

/// Drives the watch app for the demo video. Skipped unless TEST_RUNNER_DEMO_TOUR=1 is set.
@MainActor
final class WatchDemoTour: XCTestCase {
    let app = XCUIApplication()

    private func mark(_ s: String) { print("TOUR \(s) \(Date().timeIntervalSince1970)") }
    private func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func crown(_ delta: Double) { XCUIDevice.shared.rotateDigitalCrown(delta: delta) }

    @discardableResult
    private func tap(_ id: String) -> Bool {
        let e = element(id)
        _ = e.waitForExistence(timeout: 3)
        for _ in 0..<45 where !(e.exists && e.isHittable) { crown(0.3) }
        for _ in 0..<45 where !(e.exists && e.isHittable) { crown(-0.3) }
        guard e.exists && e.isHittable else { mark("MISSED \(id)"); return false }
        e.tap()
        pause()
        return true
    }
    private func scroll(_ times: Int) {
        for _ in 0..<times { crown(0.6); pause(0.8) }
    }
    private func back() {
        let b = app.navigationBars.buttons.firstMatch
        if b.waitForExistence(timeout: 3) { b.tap() } else { mark("MISSED back") }
        pause(0.8)
    }
    private func cap(_ text: String) { mark("CAP|\(text)|") }
    private func visit(_ id: String, scrolls: Int) {
        guard tap(id) else { return }
        scroll(scrolls)
        back()
    }

    func testTour() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_TOUR"] == "1", "demo recording only")
        app.launch()
        XCTAssertTrue(element("nav.wellness").waitForExistence(timeout: 60))
        pause(1)
        mark("BEGIN")
        cap("Dashboard: scores, activity, heart and sleep")
        scroll(5)
        for _ in 0..<8 { crown(-1.0) }
        pause()
        cap("Wellness score and factors")
        visit("nav.wellness", scrolls: 3)
        cap("Metric detail")
        visit("metric.heartRate", scrolls: 2)
        cap("Heart")
        visit("nav.heart", scrolls: 3)
        cap("Heart rate variability")
        visit("nav.hrv", scrolls: 3)
        cap("Recovery")
        visit("nav.recovery", scrolls: 3)
        cap("Sleep")
        visit("nav.sleep", scrolls: 3)
        cap("Activity and goals")
        visit("nav.activity", scrolls: 3)
        cap("Workout: start, pause, resume, save (simulated)")
        if tap("nav.workout") {
            if tap("workout.outdoorRun") {
                tap("workoutStart"); pause(4)
                tap("workoutPause"); tap("workoutResume")
                tap("workoutEnd"); tap("workoutSave"); tap("workoutDone")
            }
            if !app.navigationBars["Workout"].exists { back() }
            back()
        }
        cap("Guided breathing")
        if tap("nav.breathe") { tap("breathingStart"); pause(7); tap("breathingStop"); back() }
        cap("Strain and mindfulness")
        visit("nav.strain", scrolls: 3)
        cap("Respiratory")
        visit("nav.respiratory", scrolls: 2)
        cap("Journal")
        visit("nav.journal", scrolls: 1)
        cap("Settings and demo controls")
        visit("nav.settings", scrolls: 4)

        cap("Exit to the watch face")
        for _ in 0..<12 { crown(-1.0) }
        pause()
        XCUIDevice.shared.press(.home)
        pause(3)
        mark("END")
    }
}
