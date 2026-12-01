// Synthetic app interactions for the separate hosted native recording job.
import XCTest

final class AssistantNativeMenuReviewUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCurrentCustomMorph() throws { try recordVariant("custom") }

    @MainActor
    func testNativeMenu() throws { try recordVariant("nativeMenu") }

    @MainActor
    func testSourceBeforeGlass() throws { try recordVariant("sourceBeforeGlass") }

    @MainActor
    func testSourceAfterGlass() throws { try recordVariant("sourceAfterGlass") }

    @MainActor
    func testSavedFoodsNativeToolbarMenus() throws {
        let app = launch(variant: "custom")
        app.tabBars.buttons["Saved Foods"].tap()
        let menus = [
            ("saved-foods.menu.add", "Composite Food", "add"),
            ("saved-foods.menu.brand", "All Brands", "brand"),
            ("saved-foods.menu.sort", "Newest First", "sort"),
        ]
        for (identifier, expectedItem, name) in menus {
            let trigger = app.buttons[identifier]
            XCTAssertTrue(trigger.waitForExistence(timeout: 8), app.debugDescription)
            XCTAssertTrue(trigger.isHittable, app.debugDescription)
            trigger.tap()
            let item = app.buttons[expectedItem].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 8), "Expected \(expectedItem) in \(name) menu. \(app.debugDescription)")
            pause()
            capture("saved-foods-\(name)", app)
            // This fixture has no saved foods. Tap vacant content well below
            // the top-right menu, not y=0.15 (which can select a menu row).
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.72)).tap()
            XCTAssertTrue(item.waitForNonExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(app.staticTexts["No Saved Foods"].isHittable, app.debugDescription)
            XCTAssertTrue(trigger.isHittable, "The menu must dismiss without opening another sheet.")
            capture("saved-foods-\(name)-dismissed", app)
            pause()
        }
    }

    @MainActor
    func testTemporaryChatEndsWithoutCreatingHistory() throws {
        let app = launch(variant: "custom")
        let open = app.buttons["assistant.temporary.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 8), app.debugDescription)
        open.tap()
        let indicator = app.descendants(matching: .any)["assistant.temporary.indicator"].firstMatch
        XCTAssertTrue(indicator.waitForExistence(timeout: 5), app.debugDescription)
        capture("temporary-empty", app)
        let input = app.descendants(matching: .any)["assistant.temporary.input"].firstMatch
        input.tap()
        input.typeText("Temporary sample question")
        app.buttons["assistant.temporary.send"].tap()
        XCTAssertTrue(app.staticTexts["UI test response using custom instructions."].waitForExistence(timeout: 10))
        capture("temporary-reply", app)
        app.buttons["assistant.temporary.end"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(indicator.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Temporary sample question"].exists)
        app.buttons["assistant.temporary.end"].tap()
    }

    @MainActor
    private func launch(variant: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
        app.launchEnvironment["OFJ_COMPOSER_MENU_EXPERIMENT"] = variant
        app.launchArguments = ["-ofj-composer-demo", "menuReview"]
        app.launch()
        return app
    }

    @MainActor
    private func recordVariant(_ variant: String) throws {
        let app = launch(variant: variant)
        // The placeholder overlay may also inherit assistant.input. Match
        // the actual UIKit UITextView rather than the first StaticText.
        let field = app.textViews["assistant.input"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(field.isHittable, app.debugDescription)
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8), app.debugDescription)
        let draft = "Synthetic review draft"
        field.typeText(draft)
        XCTAssertEqual(field.value as? String, draft, "The real composer must contain the staged draft before recording the menus.")
        capture("\(variant)-focused-draft", app)
        let add = app.buttons["assistant.attach"]
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        let library = menuAction("assistant.attach.library", label: "Photo Library", app: app)
        XCTAssertTrue(library.waitForExistence(timeout: 5), app.debugDescription)
        pause()
        capture("\(variant)-add", app)
        dismissMenu(app)
        XCTAssertTrue(library.waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(field.value as? String, draft)
        pause()
        add.tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5), app.debugDescription)
        pause()
        library.tap() // real sample photo path, no camera/library permissions
        XCTAssertTrue(app.buttons["assistant.attachment.remove"].firstMatch.waitForExistence(timeout: 8), "The sample attachment must stage in the real composer.")
        XCTAssertEqual(field.value as? String, draft)
        pause()

        let mode = app.buttons["assistant.model-mode"]
        if !mode.isHittable { field.tap() }
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.tap()
        let smart = menuAction("assistant.model-mode.smart", label: "Smart", app: app)
        XCTAssertTrue(smart.waitForExistence(timeout: 5), app.debugDescription)
        pause()
        capture("\(variant)-reasoning", app)
        smart.tap()
        pause()
        XCTAssertTrue(mode.label.contains("Smart"), app.debugDescription)
        XCTAssertEqual(field.value as? String, draft)
        mode.tap()
        let fast = menuAction("assistant.model-mode.fast", label: "Fast", app: app)
        XCTAssertTrue(fast.waitForExistence(timeout: 5))
        pause()
        fast.tap()
        pause()
        XCTAssertTrue(mode.label.contains("Fast"), app.debugDescription)
        capture("\(variant)-settled", app)
        XCTAssertTrue(field.exists)
        XCTAssertEqual(field.value as? String, draft, "Opening, dismissing, selecting an attachment and changing modes must preserve the draft.")
    }

    @MainActor
    private func menuAction(_ id: String, label: String, app: XCUIApplication) -> XCUIElement {
        let identified = app.buttons[id].firstMatch
        if identified.waitForExistence(timeout: 3) { return identified }
        return app.buttons[label].firstMatch
    }

    @MainActor
    private func dismissMenu(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
    }

    private func pause() { Thread.sleep(forTimeInterval: 0.7) }

    @MainActor
    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
