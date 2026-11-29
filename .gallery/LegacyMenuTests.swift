import XCTest

final class ScreenshotTests: XCTestCase {
    @MainActor func testOpenMenu() throws {
        let app = XCUIApplication(bundleIdentifier:"k3vnc.OpenFoodJournal")
        app.launchEnvironment = ["OFJ_UI_TEST_MODE":"1","OFJ_SCREENSHOT_MODE":"1","OFJ_TAB":"assistant","OFJ_PAGE":"attachments","TZ":"UTC"]
        app.launchArguments = ["-AppleLanguages","(en)","-AppleLocale","en_US","-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryL"]
        app.launch()
        let menu=app.buttons["Add attachment"]
        XCTAssertTrue(menu.waitForExistence(timeout:12))
        menu.tap()
        XCTAssertTrue(app.buttons["Attach PDF"].waitForExistence(timeout:5))
        let image=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        image.name="legacy-menu"
        image.lifetime = .keepAlways
        add(image)
    }
}
