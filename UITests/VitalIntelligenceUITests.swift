import XCTest

@MainActor
final class VitalIntelligenceUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Scrolls until the element can be tapped.
    @discardableResult
    private func reveal(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = element(id)
        _ = e.waitForExistence(timeout: 4)
        for _ in 0..<10 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, "could not reach \(id)", file: file, line: line)
        return e
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) { reveal(id, file: file, line: line).tap() }
    private func tab(_ name: String) { app.tabBars.buttons[name].tap() }

    private func launch() {
        app.launch()
        XCTAssertTrue(element("demoBadge").waitForExistence(timeout: 30))
        XCTAssertTrue(element("wellnessLink").waitForExistence(timeout: 30))
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testFirstLaunchAndDemoMode() {
        app.launchArguments.append("-firstLaunch")
        app.launch()
        XCTAssertTrue(element("welcomeTitle").waitForExistence(timeout: 30))
        tap("useDemo")
        XCTAssertTrue(element("demoBadge").waitForExistence(timeout: 10))
        XCTAssertTrue(element("wellnessLink").waitForExistence(timeout: 30))
    }

    /// Real HealthKit path: entitlement, usage text, system permission sheet and an empty store.
    func testHealthKitAuthorizationAndEmptyState() {
        // iOS asks only once, so forget any earlier answer.
        app.resetAuthorizationStatus(for: .health)
        app.launchArguments.append("-firstLaunch")
        app.launch()
        XCTAssertTrue(element("welcomeTitle").waitForExistence(timeout: 30))
        tap("useHealth")
        let turnOnAll = app.descendants(matching: .any)["UIA.Health.AuthSheet.AllCategoryButton"].firstMatch
        let empty = app.staticTexts["No health data yet"]
        XCTAssertTrue(turnOnAll.waitForExistence(timeout: 30), "permission sheet did not appear")
        attach("health-permission-sheet")
        turnOnAll.tap()
        // The confirm button sits below the list, and its wording differs between iOS releases.
        let confirm = app.buttons.matching(NSPredicate(format:
            "identifier == 'UIA.Health.Allow.Button' OR label IN {'Allow', 'Continue', 'Done'}")).firstMatch
        for _ in 0..<15 where !(confirm.exists && confirm.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()
        XCTAssertTrue(empty.waitForExistence(timeout: 60))
        XCTAssertFalse(element("demoBadge").exists, "no demo data may appear in Health mode")
        attach("health-empty")
    }

    func testDashboardNavigation() {
        launch()
        for name in ["Health", "Trends", "Coach", "Settings", "Today"] {
            tab(name)
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5), name)
            XCTAssertTrue(element("demoBadge").exists, "demo badge missing on \(name)")
        }
        tap("wellnessLink")
        XCTAssertTrue(element("scoreRing").waitForExistence(timeout: 5))
        attach("wellness")
    }

    func testMetricSelection() {
        launch()
        tap("metric.restingHeartRate")
        XCTAssertTrue(app.navigationBars["Resting HR"].waitForExistence(timeout: 5))
        app.segmentedControls.buttons["7D"].tap()
        XCTAssertTrue(element("chartReadout").exists)
        attach("metric-detail")
    }

    func testSleepCharts() {
        launch()
        tap("sleepLink")
        XCTAssertTrue(app.navigationBars["Sleep"].waitForExistence(timeout: 5))
        reveal("hypnogram")
        attach("sleep")
    }

    func testWorkoutStartPauseResumeComplete() {
        launch()
        tab("Health")
        tap("category.Workouts")
        tap("workout.outdoorRun")
        XCTAssertTrue(element("simulatedWorkoutLabel").waitForExistence(timeout: 5))
        tap("workoutStart")
        XCTAssertTrue(element("workoutElapsed").waitForExistence(timeout: 5))
        sleep(3)
        tap("workoutPause")
        XCTAssertTrue(element("workoutPaused").waitForExistence(timeout: 3))
        let frozen = element("workoutElapsed").label
        sleep(2)
        XCTAssertEqual(element("workoutElapsed").label, frozen, "time advanced while paused")
        tap("workoutResume")
        sleep(2)
        XCTAssertNotEqual(element("workoutElapsed").label, frozen)
        attach("workout-active")
        tap("workoutEnd")
        XCTAssertTrue(element("workoutSummary").waitForExistence(timeout: 5))
        tap("workoutSave")
        XCTAssertTrue(element("workoutResult").waitForExistence(timeout: 5))
        XCTAssertEqual(element("workoutResult").label, "Saved to demo history")
        tap("workoutDone")
    }

    func testBreathingSession() {
        launch()
        tab("Coach")
        tap("breathingLink")
        tap("breathingStart")
        XCTAssertTrue(element("breathingPause").waitForExistence(timeout: 3))
        XCTAssertEqual(element("breathingPhase").label, "Breathe in")
        tap("breathingPause")
        tap("breathingResume")
        attach("breathing")
        tap("breathingStop")
        XCTAssertTrue(element("breathingStart").waitForExistence(timeout: 3))
    }

    func testNotificationSettings() {
        launch()
        tab("Settings")
        tap("notificationsLink")
        let toggle = app.switches["reminder.activity"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(app.staticTexts["Hour 14:00"].waitForExistence(timeout: 3))
    }

    func testGoalConfiguration() {
        launch()
        tab("Settings")
        tap("goalsLink")
        XCTAssertTrue(app.staticTexts["Steps: 8,000 "].waitForExistence(timeout: 5))
        app.steppers["goal.Steps"].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["Steps: 8,500 "].waitForExistence(timeout: 5))
    }

    func testDataDeletion() {
        launch()
        tab("Coach")
        tap("journalLink")
        let field = app.textFields["journalField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Temporary note\n")
        tap("journalAdd")
        XCTAssertTrue(app.staticTexts["Temporary note"].waitForExistence(timeout: 5))
        tab("Settings")
        tap("deleteData")
        let confirm = app.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        reveal("settingsMessage")
        tab("Coach")
        XCTAssertTrue(app.staticTexts["No entries yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Temporary note"].exists)
    }

    func testSimulatorControlsAdvanceClock() {
        launch()
        tab("Settings")
        tap("simulatorControls")
        reveal("advanceDay").tap()
        XCTAssertTrue(app.staticTexts["Day +1"].waitForExistence(timeout: 5))
        tap("resetDemo")
        XCTAssertTrue(app.staticTexts["Day +0"].waitForExistence(timeout: 5))
    }

    func testLandscapeAndAppearances() {
        for (appearance, name) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
            XCUIDevice.shared.appearance = appearance
            launch()
            attach("today-\(name)")
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(element("wellnessLink").waitForExistence(timeout: 10))
            attach("today-landscape-\(name)")
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCUIDevice.shared.appearance = .light
    }
}
