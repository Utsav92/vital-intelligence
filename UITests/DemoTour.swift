import XCTest

/// Drives the app for the demo video. Skipped unless TEST_RUNNER_DEMO_TOUR=1 is set for xcodebuild.
@MainActor
final class DemoTour: XCTestCase {
    let app = XCUIApplication()

    private func mark(_ s: String) { print("TOUR \(s) \(Date().timeIntervalSince1970)") }
    private func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Scrolls toward the element, then taps it. A miss is logged, not fatal.
    @discardableResult
    private func tap(_ e: XCUIElement, _ name: String) -> Bool {
        _ = e.waitForExistence(timeout: 3)
        for _ in 0..<12 where !(e.exists && e.isHittable) {
            if e.exists && e.frame.midY < 150 { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
        guard e.exists && e.isHittable else { mark("MISSED \(name)"); return false }
        e.tap()
        pause()
        return true
    }
    @discardableResult private func tap(_ id: String) -> Bool { tap(element(id), id) }
    private func tapLabel(_ label: String) -> Bool {
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch, label)
    }

    private func scroll(_ times: Int) {
        for _ in 0..<times { app.swipeUp(velocity: .slow); pause(0.7) }
    }
    private func back() {
        let b = app.navigationBars.buttons["BackButton"].firstMatch
        (b.exists ? b : app.navigationBars.buttons.firstMatch).tap()
        pause(0.8)
    }
    /// Opens a link, shows the page, returns.
    private func visit(_ id: String, scrolls: Int = 1) {
        guard tap(id) else { return }
        scroll(scrolls)
        back()
    }
    private func visitLabel(_ label: String, scrolls: Int = 1) {
        guard tapLabel(label) else { return }
        scroll(scrolls)
        back()
    }
    private func tab(_ name: String) { app.tabBars.buttons[name].tap(); pause() }
    private func cap(_ text: String) { mark("CAP|\(text)|") }
    private func toggle(_ name: String) {
        let s = app.switches[name].firstMatch
        if s.waitForExistence(timeout: 3) { tap(s.switches.firstMatch, name) } else { mark("MISSED \(name)") }
    }
    private func plus(_ stepper: XCUIElement, _ times: Int = 1) {
        guard stepper.waitForExistence(timeout: 3) else { mark("MISSED stepper"); return }
        for _ in 0..<times { stepper.buttons.element(boundBy: 1).tap(); pause(0.5) }
    }
    private func top() { for _ in 0..<5 { app.swipeDown(velocity: .fast) }; pause(0.5) }

    func testPart1() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_TOUR"] == "1", "demo recording only")
        continueAfterFailure = false
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home); pause()
        XCUIDevice.shared.press(.home); pause()
        let icon = home.icons["Vital"].firstMatch
        for _ in 0..<3 where !(icon.exists && icon.isHittable) { home.swipeLeft(); pause(0.8) }
        XCTAssertTrue(icon.exists && icon.isHittable, "app icon not found")
        mark("BEGIN")
        cap("Home screen: open Vital")
        pause(2.5)
        icon.tap()

        cap("Welcome: privacy first, choose Health or demo data")
        XCTAssertTrue(element("welcomeTitle").waitForExistence(timeout: 30))
        pause(2.5); scroll(1)
        tap("useDemo")
        XCTAssertTrue(element("wellnessLink").waitForExistence(timeout: 30))

        cap("Today: wellness, recovery, sleep, activity, heart and insights")
        pause(2); scroll(3); top()
        cap("Wellness score with its explained factors")
        visit("wellnessLink", scrolls: 2)
        cap("Recovery estimate")
        visit("recoveryLink", scrolls: 2)
        cap("Sleep: stages, hypnogram and trends")
        visit("sleepLink", scrolls: 3)
        cap("Activity: goal rings and daily totals")
        visit("activityCard", scrolls: 2)
        cap("Metric detail: ranges, scrub the chart, personal baseline")
        if tap("metric.restingHeartRate") {
            for r in ["7D", "90D", "30D"] where app.segmentedControls.buttons[r].exists { tap(app.segmentedControls.buttons[r], r) }
            let readout = element("chartReadout")
            if readout.exists {
                let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: readout.frame.maxY + 90))
                from.press(forDuration: 0.3, thenDragTo: from.withOffset(CGVector(dx: 280, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.8)
            }
            scroll(2); back()
        }
        mark("END")
    }

    func testPart2() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_TOUR"] == "1", "demo recording only")
        continueAfterFailure = false
        app.activate()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
        pause(1)
        mark("BEGIN")
        tab("Health")
        cap("Heart: current, resting and walking rates, zones")
        visit("category.Heart", scrolls: 2)
        cap("Heart rate variability (SDNN) against your baseline")
        visit("category.HRV", scrolls: 2)
        cap("Respiratory rate, blood oxygen and wrist temperature")
        visit("category.Respiratory")
        cap("Cardio fitness (VO2 max)")
        visit("category.Cardio fitness")
        cap("Strain and mindfulness")
        visit("category.Strain and mindfulness", scrolls: 2)
        cap("ECG research view (synthetic trace, no diagnosis)")
        visit("category.ECG research view")
        cap("Workout: start, pause, resume, end and save (simulated)")
        if tap("category.Workouts") {
            if tap("workout.outdoorRun") {
                tap("workoutStart"); pause(5)
                tap("workoutPause"); pause(); tap("workoutResume"); pause(2)
                tap("workoutEnd"); pause(1.5)
                tap("workoutSave"); pause()
                tap("workoutDone")
            }
            if !app.navigationBars["Workouts"].exists { back() }
            cap("Workout history")
            scroll(2); back()
        }
        cap("Every measurement in one list")
        scroll(4); top()

        tab("Trends")
        cap("Trends: two metrics, correlation and wellness history")
        scroll(3); top()
        for range in ["Day", "Week", "90 days", "Month"] { tap(app.segmentedControls.buttons[range], range); pause() }
        mark("END")
    }

    func testPart3() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_TOUR"] == "1", "demo recording only")
        continueAfterFailure = false
        app.activate()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
        pause(1)
        mark("BEGIN")
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        tab("Coach")
        cap("Coach: insights, demo ML pattern and statistical forecasts")
        pause(2); scroll(2); top()
        cap("Guided breathing")
        if tap("breathingLink") {
            tap("breathingStart"); pause(9); tap("breathingStop"); back()
        }
        cap("Daily check-in")
        if tap("checkInLink") {
            plus(app.steppers["rating.Energy"].firstMatch)
            plus(app.steppers["rating.Mood"].firstMatch)
            if !tap("saveCheckIn") { back() }
        }
        cap("Wellness journal: add an entry")
        if tap("journalLink") {
            let field = app.textFields["journalField"]
            if tap(field, "journalField") { field.typeText("Good run today\n"); pause(); tap("journalAdd"); pause(1.5) }
            back()
        }
        cap("Mindfulness history")
        _ = tapLabel("Mindfulness history"); pause(1.5); back()
        cap("Adjust your goals")
        if app.steppers["goal.Steps"].waitForExistence(timeout: 2) || true {
            for _ in 0..<5 where !(app.steppers["goal.Steps"].exists && app.steppers["goal.Steps"].isHittable) { app.swipeUp(velocity: .slow) }
            plus(app.steppers["goal.Steps"], 3)
        }
        top()

        tab("Settings")
        cap("Reminders with quiet hours")
        if tap("notificationsLink") {
            toggle("reminder.activity")
            let allow = home.buttons["Allow"]
            if allow.waitForExistence(timeout: 3) { pause(); allow.tap(); pause() }
            scroll(2); back()
        }
        cap("Goals and adjustable score weights")
        visit("goalsLink", scrolls: 0)
        visitLabel("Score weights")
        mark("END")
    }

    func testPart4() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_TOUR"] == "1", "demo recording only")
        continueAfterFailure = false
        app.activate()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
        pause(1)
        mark("BEGIN")
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        tab("Settings")
        cap("Simulator controls: switch to a poor-sleep profile")
        if tap("simulatorControls") {
            tap("profilePicker")
            tap(app.buttons["Poor sleep night"].firstMatch, "Poor sleep night")
            scroll(2); back()
            tab("Today"); top()
            cap("The whole app re-analyses the new data")
            pause(2.5)
            visit("sleepLink", scrolls: 1)
            tab("Settings")
        }
        cap("Units: metric or imperial")
        if tapLabel("Units") {
            tap(app.buttons["Imperial"].firstMatch, "Imperial")
            tab("Health"); scroll(2); pause(); top()
            tab("Settings")
            _ = tapLabel("Units"); tap(app.buttons["Metric"].firstMatch, "Metric")
        }
        cap("Privacy information and data export")
        visitLabel("Privacy information", scrolls: 2)
        tap(app.buttons["Prepare data export"].firstMatch, "export"); pause(1.5)
        cap("Model information and data sources")
        visit("modelsLink", scrolls: 3)
        visitLabel("Data sources", scrolls: 0)
        top()
        cap("Real Health mode: Apple's permission prompt, no demo data mixed in")
        toggle("demoToggle")
        let turnOnAll = app.descendants(matching: .any)["UIA.Health.AuthSheet.AllCategoryButton"].firstMatch
        if !turnOnAll.waitForExistence(timeout: 5) { tap(app.buttons["Allow Health Access"].firstMatch, "Allow Health Access") }
        if turnOnAll.waitForExistence(timeout: 20) {
            pause(2); turnOnAll.tap(); pause()
            let confirm = app.buttons.matching(NSPredicate(format:
                "identifier == 'UIA.Health.Allow.Button' OR label IN {'Allow', 'Continue', 'Done'}")).firstMatch
            for _ in 0..<15 where !(confirm.exists && confirm.isHittable) { app.swipeUp(velocity: .fast) }
            if confirm.exists { confirm.tap(); pause(2) }
        } else { mark("MISSED health sheet") }
        tab("Today"); pause(3)
        tab("Settings"); top()
        toggle("demoToggle")
        cap("Delete all app data")
        if tap("deleteData") {
            tap(app.buttons["Delete"].firstMatch, "Delete"); pause(2)
        }

        cap("Exit to the home screen")
        tab("Today"); pause(1.5)
        XCUIDevice.shared.press(.home)
        pause(3)
        mark("END")
    }
}
