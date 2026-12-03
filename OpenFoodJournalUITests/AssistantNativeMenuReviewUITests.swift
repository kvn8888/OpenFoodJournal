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
        let question = "What do you see in this photo?"
        let add = app.buttons["assistant.attach"]
        let removeAttachment = app.buttons["assistant.attachment.remove"].firstMatch
        let sentPhoto = app.descendants(matching: .any)["assistant.temporary.photo"].firstMatch
        let notice = app.staticTexts["assistant.temporary.disclosure"]
        let historyRows = app.buttons.matching(identifier: "assistant.sidebar.thread")

        XCTAssertTrue(normalTitle.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(historyRows.firstMatch.waitForExistence(timeout: 10))
        let originalHistoryCount = historyRows.count
        app.buttons["assistant.sidebar.close"].tap()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(question)
        toggle.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertTrue(composer.exists)
        XCTAssertTrue(app.tabBars.buttons["Assistant"].exists)
        XCTAssertEqual(input.value as? String, question)
        XCTAssertTrue(add.isEnabled)
        XCTAssertTrue(app.buttons["assistant.model-mode"].isEnabled)
        XCTAssertEqual(app.buttons.matching(identifier: "About Temporary Chat").count, 1)
        XCTAssertFalse(app.staticTexts["I have rice, carrots and peas left from dinner. What could I do with them?"].exists)

        add.tap()
        let library = app.buttons["assistant.attach.library"]
        let available = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: library)
        XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: 8), .completed)
        library.tap() // The demo stages a generated photo using the real Library action.
        XCTAssertTrue(removeAttachment.waitForExistence(timeout: 10))
        toggle.tap()
        XCTAssertTrue(normalTitle.waitForExistence(timeout: 10))
        XCTAssertEqual(input.value as? String, question)
        XCTAssertTrue(removeAttachment.exists)
        toggle.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertEqual(input.value as? String, question)
        XCTAssertTrue(removeAttachment.exists)
        XCTAssertTrue(notice.label.contains("OFJ doesn’t save this chat."))
        XCTAssertLessThanOrEqual(notice.frame.maxY, composer.frame.minY,
                                 "The privacy disclosure must be readable above the photo composer.")
        captureTemporaryGallery("assistant-temporary-inline", app)

        app.buttons["assistant.send"].tap()
        let reply = app.staticTexts["I received your photo in Temporary Chat."]
        XCTAssertTrue(reply.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(app.staticTexts[question].exists)
        XCTAssertTrue(sentPhoto.exists)
        XCTAssertFalse(removeAttachment.exists)
        captureTemporaryGallery("assistant-temporary-inline-reply", app)

        toggle.tap()
        XCTAssertTrue(normalTitle.waitForExistence(timeout: 10))
        XCTAssertNotEqual(input.value as? String, question)
        XCTAssertFalse(removeAttachment.exists)
        XCTAssertFalse(reply.exists)
        XCTAssertFalse(sentPhoto.exists)
        toggle.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts[question].exists)
        XCTAssertFalse(sentPhoto.exists)
        app.tabBars.buttons["Journal"].tap()
        app.tabBars.buttons["Assistant"].tap()
        XCTAssertTrue(normalTitle.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(historyRows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(historyRows.count, originalHistoryCount)
        XCTAssertTrue(historyRows.matching(NSPredicate(format: "label BEGINSWITH %@", "Lunch at home")).firstMatch.exists)

    }

    @MainActor
    func testTemporaryDraftClearsOnBackground() throws {
        continueAfterFailure = false
        let app = launch(variant: "custom")
        let title = app.navigationBars["Lunch at home"]
        let toggle = app.buttons["assistant.temporary.toggle"]
        let input = app.textViews["assistant.input"]
        let privateDraft = "Unsent temporary draft"
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        let history = app.buttons["assistant.sidebar.open"]
        let historyRows = app.buttons.matching(identifier: "assistant.sidebar.thread")
        history.tap()
        XCTAssertTrue(historyRows.firstMatch.waitForExistence(timeout: 10))
        let normalHistoryCount = historyRows.count
        app.buttons["assistant.sidebar.close"].tap()
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        toggle.tap()
        let notice = app.staticTexts["assistant.temporary.disclosure"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        input.tap()
        input.typeText(privateDraft)
        XCTAssertEqual(input.value as? String, privateDraft)
        XCTAssertFalse(app.buttons["assistant.input.save-prompt"].exists)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        app.activate()
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertNotEqual(input.value as? String, privateDraft)
        toggle.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertNotEqual(input.value as? String, privateDraft)
        history.tap()
        XCTAssertTrue(historyRows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(historyRows.count, normalHistoryCount)
        let original = historyRows.matching(NSPredicate(format: "label BEGINSWITH %@", "Lunch at home")).firstMatch
        XCTAssertTrue(original.exists)
        original.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertNotEqual(input.value as? String, privateDraft)
    }

    /// Export the two requested visual states directly from their interactive test.
    @MainActor
    private func captureTemporaryGallery(_ route: String, _ app: XCUIApplication) {
        let environment = ProcessInfo.processInfo.environment
        if environment["OFJ_CAPTURE_SCREENSHOTS"] == "1",
           let routes = environment["OFJ_SCREENSHOT_SCREENS"]?.split(separator: ","),
           routes.contains(Substring(route)),
           let appearance = environment["OFJ_SCREENSHOT_APPEARANCE"] {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "ofj--\(route)--\(appearance)"
            attachment.lifetime = .keepAlways
            add(attachment)
        } else {
            capture(route, app)
        }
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
