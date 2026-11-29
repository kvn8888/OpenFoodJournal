import XCTest

/// Before/after evidence for the iPad design review. The review workflow
/// copies this file into the *base* commit's UI-test target and builds that
/// base with the iPad device family enabled, so these stills show how the
/// prior (phone) layout stretches onto an iPad. It only reads the Debug
/// fixture store and must compile against the base source unchanged.
final class IPadBaselineCaptureTests: XCTestCase {
    @MainActor
    func testBaselineLandscape() throws {
        try captureRoots(orientation: .landscapeLeft, prefix: "base-landscape")
    }

    @MainActor
    func testBaselinePortrait() throws {
        try captureRoots(orientation: .portrait, prefix: "base-portrait")
    }

    @MainActor
    private func captureRoots(orientation: UIDeviceOrientation, prefix: String) throws {
        guard ProcessInfo.processInfo.environment["OFJ_IPAD_REVIEW"] == "1" else {
            throw XCTSkip("iPad review captures are an explicit CI action.")
        }
        continueAfterFailure = true
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
        app.launchEnvironment["OFJ_SCREENSHOT_MODE"] = "1"
        app.launchEnvironment["TZ"] = "UTC"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1.5)
        capture("\(prefix)-journal")
        // The base still says "Food Bank"; Design B builds say "Saved Foods".
        for (title, name) in [("Food Bank", "food-bank"), ("History", "history"), ("Assistant", "assistant")] {
            let tab = app.tabBars.buttons[title].firstMatch
            if tab.waitForExistence(timeout: 3) {
                tab.tap()
            } else {
                let fallback = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
                guard fallback.waitForExistence(timeout: 3) else { continue }
                fallback.tap()
            }
            Thread.sleep(forTimeInterval: 1.5)
            capture("\(prefix)-\(name)")
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "ofjipad--\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
