import XCTest

/// Opening shot for the demo video: the watch face, then Vital opening. The watch home screen
/// cannot be driven by XCUITest, so the app is launched directly.
@MainActor
final class WatchDemoIntro: XCTestCase {
    private func mark(_ s: String) { print("TOUR \(s) \(Date().timeIntervalSince1970)") }

    func testIntro() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_TOUR"] == "1", "demo recording only")
        let app = XCUIApplication()
        XCUIDevice.shared.press(.home)
        sleep(3)
        mark("BEGIN")
        mark("CAP|Watch face, then Vital opens|")
        sleep(3)
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["nav.wellness"].firstMatch.waitForExistence(timeout: 30))
        sleep(3)
        mark("END")
    }
}
