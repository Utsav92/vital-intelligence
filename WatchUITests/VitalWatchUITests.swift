import XCTest

@MainActor
final class VitalWatchUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @discardableResult
    private func reveal(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = element(id)
        _ = e.waitForExistence(timeout: 5)
        for _ in 0..<40 where !(e.exists && e.isHittable) { XCUIDevice.shared.rotateDigitalCrown(delta: 0.3) }
        XCTAssertTrue(e.exists && e.isHittable, "could not reach \(id)", file: file, line: line)
        return e
    }

    private func open(_ screen: String) {
        app.launchArguments += ["-screen", screen]
        app.launch()
    }

    func testDashboardAndMetricDetail() {
        app.launch()
        XCTAssertTrue(element("nav.wellness").waitForExistence(timeout: 60))
        XCTAssertTrue(element("demoBadge").exists)
        reveal("metric.restingHeartRate").tap()
        XCTAssertTrue(app.navigationBars["Resting HR"].waitForExistence(timeout: 10))
    }

    func testWorkoutLifecycle() {
        open("workout")
        reveal("workout.outdoorRun").tap()
        reveal("workoutStart").tap()
        XCTAssertTrue(element("workoutElapsed").waitForExistence(timeout: 10))
        reveal("workoutPause").tap()
        reveal("workoutResume").tap()
        reveal("workoutEnd").tap()
        reveal("workoutSave").tap()
        XCTAssertTrue(element("workoutResult").waitForExistence(timeout: 10))
    }

    func testBreathing() {
        open("breathe")
        reveal("breathingStart").tap()
        reveal("breathingPause").tap()
        reveal("breathingStop").tap()
        XCTAssertTrue(element("breathingStart").waitForExistence(timeout: 10))
    }

    func testEveryScreenOpens() {
        for screen in ["wellness", "heart", "hrv", "recovery", "sleep", "activity", "strain", "respiratory", "journal", "settings"] {
            app.launchArguments = ["-uiTesting", "-screen", screen]
            app.launch()
            let title = ["hrv": "HRV"][screen] ?? screen.capitalized
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 30), screen)
            app.terminate()
        }
    }
}
