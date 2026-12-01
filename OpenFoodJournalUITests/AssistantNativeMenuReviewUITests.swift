// Synthetic app interactions for the separate hosted native recording job.
import XCTest

final class AssistantNativeMenuReviewUITests: XCTestCase {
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
        for (index, identifier) in ["saved-foods.menu.add", "saved-foods.menu.brand", "saved-foods.menu.sort"].enumerated() {
            let trigger = app.descendants(matching: .any)[identifier].firstMatch
            XCTAssertTrue(trigger.waitForExistence(timeout: 8), app.debugDescription)
            trigger.tap()
            pause()
            capture("saved-foods-\(index)", app)
            dismissMenu(app)
            pause()
        }
    }

    @MainActor
    func testTemporaryChatEndsWithoutCreatingHistory() throws {
        continueAfterFailure = false
        let app = launch(variant: "custom")
        let toggle = app.buttons["assistant.temporary.toggle"]
        let input = app.textViews["assistant.input"]
        let composer = app.descendants(matching: .any)["assistant.composer"].firstMatch
        let history = app.buttons["assistant.sidebar.open"]
        let normalTitle = app.navigationBars["Lunch at home"]
        let normalDraft = "Keep my regular draft"
        let privateQuestion = "Temporary sample question"

        XCTAssertTrue(normalTitle.waitForExistence(timeout: 10))
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(normalDraft)
        XCTAssertEqual(input.value as? String, normalDraft)
        let add = app.buttons["assistant.attach"]
        add.tap()
        let library = app.buttons["assistant.attach.library"]
        XCTAssertTrue(library.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"), object: library
        )], timeout: 5), .completed, "The sample action must be hittable in the opened panel.")
        library.tap() // generated sample photo; no real Photos access
        let removeAttachment = app.buttons["assistant.attachment.remove"].firstMatch
        XCTAssertTrue(removeAttachment.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(input.value as? String, normalDraft)
        capture("temporary-inline-normal-before", app)

        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        let notice = app.staticTexts["This chat won’t appear in OFJ history or iCloud."]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(composer.exists)
        XCTAssertTrue(input.exists)
        XCTAssertTrue(history.exists)
        XCTAssertTrue(app.tabBars.buttons["Assistant"].waitForExistence(timeout: 5),
                      "Temporary mode remains on the existing Assistant tab with its navigation and composer.")
        XCTAssertTrue(toggle.label.contains("End Temporary Chat"))
        XCTAssertEqual(app.buttons.matching(identifier: "About Temporary Chat").count, 1)
        XCTAssertFalse(add.isEnabled, "Attachments are unavailable in text-only Temporary Chat.")
        XCTAssertFalse(removeAttachment.isHittable)
        XCTAssertNotEqual(input.value as? String, normalDraft)
        XCTAssertFalse(app.staticTexts["I have rice, carrots and peas left from dinner. What could I do with them?"].exists)
        capture("temporary-inline-empty", app)

        input.tap()
        input.typeText(privateQuestion)
        XCTAssertEqual(input.value as? String, privateQuestion)
        XCTAssertFalse(app.buttons["assistant.model-mode"].isEnabled)
        app.buttons["assistant.send"].tap()
        XCTAssertTrue(app.staticTexts["This is a temporary sample response."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts[privateQuestion].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "About Temporary Chat").count, 1)
        capture("temporary-inline-reply", app)

        toggle.tap()
        XCTAssertTrue(normalTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, normalDraft)
        XCTAssertTrue(removeAttachment.waitForExistence(timeout: 5))
        XCTAssertTrue(add.isEnabled)
        XCTAssertFalse(app.staticTexts[privateQuestion].exists)
        capture("temporary-inline-restored", app)

        toggle.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[privateQuestion].exists)
        capture("temporary-inline-reopened", app)
        // Leaving the tab also ends this fresh temporary session.
        app.tabBars.buttons["Journal"].tap()
        app.tabBars.buttons["Assistant"].tap()
        XCTAssertTrue(normalTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, normalDraft)
        XCTAssertTrue(removeAttachment.exists)
        XCTAssertFalse(app.staticTexts[privateQuestion].exists)
    }

    @MainActor
    func testTemporaryDraftClearsOnBackground() throws {
        continueAfterFailure = false
        let app = launch(variant: "custom")
        let title = app.navigationBars["Lunch at home"]
        let toggle = app.buttons["assistant.temporary.toggle"]
        let input = app.textViews["assistant.input"]
        let normalDraft = "Regular draft before background"
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        let history = app.buttons["assistant.sidebar.open"]
        let historyRows = app.buttons.matching(identifier: "assistant.sidebar.thread")
        history.tap()
        XCTAssertTrue(historyRows.firstMatch.waitForExistence(timeout: 10))
        let normalHistoryCount = historyRows.count
        app.buttons["assistant.sidebar.close"].tap()
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText(normalDraft)
        toggle.tap()
        let notice = app.staticTexts["This chat won’t appear in OFJ history or iCloud."]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("Unsent temporary draft")
        XCTAssertEqual(input.value as? String, "Unsent temporary draft")
        XCTAssertFalse(app.buttons["assistant.input.save-prompt"].exists)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        app.activate()
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertEqual(input.value as? String, normalDraft)
        toggle.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertNotEqual(input.value as? String, "Unsent temporary draft")
        history.tap()
        XCTAssertTrue(historyRows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(historyRows.count, normalHistoryCount)
        let original = historyRows.matching(NSPredicate(format: "label BEGINSWITH %@", "Lunch at home")).firstMatch
        XCTAssertTrue(original.exists)
        original.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(input.value as? String, normalDraft)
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
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), app.debugDescription)
        field.tap()
        field.typeText("Synthetic review draft")
        let add = app.buttons["assistant.attach"]
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        let library = menuAction("assistant.attach.library", label: "Photo Library", app: app)
        XCTAssertTrue(library.waitForExistence(timeout: 5), app.debugDescription)
        pause()
        capture("\(variant)-add", app)
        dismissMenu(app)
        pause()
        add.tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5), app.debugDescription)
        pause()
        library.tap() // real sample photo path, no camera/library permissions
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
        mode.tap()
        let fast = menuAction("assistant.model-mode.fast", label: "Fast", app: app)
        XCTAssertTrue(fast.waitForExistence(timeout: 5))
        pause()
        fast.tap()
        pause()
        capture("\(variant)-settled", app)
        XCTAssertTrue(field.exists)
    }

    @MainActor
    private func menuAction(_ id: String, label: String, app: XCUIApplication) -> XCUIElement {
        let identified = app.descendants(matching: .any)[id].firstMatch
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
