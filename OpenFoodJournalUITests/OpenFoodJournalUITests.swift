//
//  OpenFoodJournalUITests.swift
//  OpenFoodJournalUITests
//
//  Created by Kevin Chen on 3/19/26.
//

import XCTest

final class OpenFoodJournalUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
        app.launch()
    }

    @MainActor
    func testMenuFilm() throws {
        app.launchArguments = ["-ofj-composer-demo", "menuReview"]
        app.launch()
        let input = app.descendants(matching: .any).matching(identifier: "assistant.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 8))
        input.tap()
        if app.textFields["assistant.input"].exists { app.textFields["assistant.input"].typeText("Testing") }
        let mode = app.buttons["assistant.model-mode"]
        let plus = app.buttons["assistant.attach"]
        let outside = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.32))
        plus.tap()
        XCTAssertTrue(app.buttons["assistant.attach.library"].waitForExistence(timeout: 3))
        captureFrame("01-attachments")
        outside.tap()
        mode.tap()
        XCTAssertTrue(app.buttons["assistant.model-mode.smart"].waitForExistence(timeout: 3))
        captureFrame("02-model-picker")
        outside.tap()
        Thread.sleep(forTimeInterval: 0.8)
        captureFrame("03-bare-controls")
        XCTAssertTrue(plus.isHittable)
    }

    @MainActor
    private func captureFrame(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testScrollAndSidebarFilm() throws {
        app.launchArguments = ["-ofj-composer-demo", "menuReview", "-ofj-long-transcript"]
        app.launch()
        XCTAssertTrue(app.buttons["assistant.sidebar.open"].waitForExistence(timeout: 8))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.3))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.8))
        for _ in 0..<3 { start.press(forDuration: 0.05, thenDragTo: end) }
        let latest = app.buttons["assistant.scroll-latest"]
        XCTAssertTrue(latest.waitForExistence(timeout: 3))
        captureFrame("04-scroll-to-latest")
        latest.tap()
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.14, dy: 0.46))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.46))
        left.press(forDuration: 0.05, thenDragTo: right, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["assistant.sidebar.close"].waitForExistence(timeout: 3))
        right.press(forDuration: 0.05, thenDragTo: left, withVelocity: .fast, thenHoldForDuration: 0)
        let open = app.buttons["assistant.sidebar.open"]
        open.tap()
        let close = app.buttons["assistant.sidebar.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        close.tap()
        open.tap()
        let search = app.buttons["assistant.sidebar.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        let field = app.textFields["assistant.sidebar.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("rice")
        captureFrame("05-sidebar-search")
    }

    @MainActor
    func testRapidRetarget() throws {
        app.launchArguments = ["-ofj-composer-demo", "menuReview", "-ofj-sidebar-interrupt-probe"]
        app.launch()
        let open = app.buttons["assistant.sidebar.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 12))
        open.tap()
        XCTAssertTrue(app.staticTexts["review.reversal"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["assistant.sidebar.search"].isHittable)
    }

    @MainActor
    func testScanBottomFilm() throws {
        app.launchArguments = ["-ofj-scan-review-demo", "interactive"]
        app.launch()
        let shutter = app.buttons["Capture photo"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 8))
        captureFrame("06-camera-marker")
        shutter.tap()
        XCTAssertTrue(app.buttons["scan.ask-assistant"].waitForExistence(timeout: 6))
        captureFrame("07-scan-review")
    }

    @MainActor
    func testSeparateProvidersAzureConnectionAndContextPresets() throws {
        app.tabBars.buttons["Journal"].tap()
        let settings = app.buttons["journal.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()

        // Debug runs the Modular Hub: provider settings live under AI & models.
        let aiModule = app.descendants(matching: .any)["settings.hub.ai"]
        XCTAssertTrue(scrollToElement(aiModule))
        aiModule.tap()

        let scanning = app.descendants(matching: .any)["settings.hub.scanning"]
        XCTAssertTrue(scanning.waitForExistence(timeout: 5))
        scanning.tap()
        let scanProvider = app.descendants(matching: .any)["settings.scan-provider"]
        XCTAssertTrue(scrollToElement(scanProvider))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let assistant = app.descendants(matching: .any)["settings.hub.assistant"]
        XCTAssertTrue(assistant.waitForExistence(timeout: 5))
        assistant.tap()
        let assistantProvider = app.descendants(matching: .any)["settings.assistant-provider"]
        XCTAssertTrue(scrollToElement(assistantProvider))
        assistantProvider.tap()
        let azureChoice = app.buttons["Azure OpenAI"]
        XCTAssertTrue(azureChoice.waitForExistence(timeout: 2))
        azureChoice.tap()

        let context = app.descendants(matching: .any)["settings.context-budget"]
        XCTAssertTrue(scrollToElement(context))
        context.tap()
        let maximum = app.buttons["Maximum"]
        XCTAssertTrue(maximum.waitForExistence(timeout: 2))
        maximum.tap()

        let solTest = app.descendants(matching: .any)["settings.azure-test.gpt-5.6-sol"]
        XCTAssertTrue(scrollToElement(solTest))
        solTest.tap()
        let status = app.descendants(matching: .any)["settings.azure-status.gpt-5.6-sol"]
        XCTAssertTrue(status.waitForExistence(timeout: 2))
        XCTAssertEqual(status.label, "Connected")
    }

    @MainActor
    func testInterruptedRunResponseInfoSourceAndStop() throws {
        app.tabBars.buttons["Assistant"].tap()

        let continueButton = app.descendants(matching: .any)["assistant.continue"]
        XCTAssertTrue(scrollToElement(continueButton), app.debugDescription)
        continueButton.tap()

        let completedResponse = app.staticTexts["UI test response with a durable source."]
        XCTAssertTrue(completedResponse.waitForExistence(timeout: 5))
        completedResponse.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Info"].waitForExistence(timeout: 2))
        app.buttons["Info"].tap()
        XCTAssertTrue(app.navigationBars["Response Info"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Context Window"].exists)
        app.buttons["Done"].tap()

        let source = app.descendants(matching: .any)["assistant.source.0"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue(source.label.contains("Test source"))

        let input = app.textFields["assistant.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 2))
        input.tap()
        input.typeText("UI_TEST_BLOCK")
        app.buttons["assistant.send"].tap()

        let stop = app.buttons["assistant.stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 3))
        stop.tap()
        XCTAssertTrue(app.staticTexts["The Assistant run was stopped."].waitForExistence(timeout: 3))
    }

    @MainActor
    func testComposerMenusKeepOutsideTapsOutOfTheDraft() throws {
        app.launchArguments = ["-ofj-composer-demo", "interactive"]
        app.launch()
        let starter = app.buttons["Plan my next meal"]
        XCTAssertTrue(starter.waitForExistence(timeout: 8))
        starter.tap()

        let mode = app.buttons["assistant.model-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 3))
        let originalChip = mode.frame
        mode.tap()
        let smart = app.buttons["assistant.model-mode.smart"]
        XCTAssertTrue(smart.waitForExistence(timeout: 3))
        XCTAssertTrue(smart.frame.intersects(originalChip), "The menu should cover the mode chip.")
        smart.tap()
        XCTAssertTrue(mode.label.contains("Smart"))

        let add = app.buttons["assistant.attach"]
        add.tap()
        let library = app.buttons["assistant.attach.library"]
        XCTAssertTrue(library.waitForExistence(timeout: 3))

        // Tap the visible Send location by coordinate. The overlay should
        // consume the event before the underlying button submits the draft.
        let send = app.buttons["assistant.send"]
        let sendFrame = send.frame
        XCTAssertFalse(sendFrame.isEmpty)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: sendFrame.midX, dy: sendFrame.midY))
            .tap()
        XCTAssertTrue(library.waitForNonExistence(timeout: 3))
        XCTAssertTrue(send.isHittable)

        // Expose the tab bar on keyboard configurations which cover it.
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        add.tap()
        XCTAssertTrue(library.waitForExistence(timeout: 3))
        let journal = app.tabBars.buttons["Journal"]
        let tabFrame = journal.frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: tabFrame.midX, dy: tabFrame.midY))
            .tap()
        XCTAssertTrue(library.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.tabBars.buttons["Assistant"].isSelected)
    }

    @MainActor
    func testMissingCredentialNoticesCanBeDismissed() throws {
        app.launchEnvironment["OFJ_UI_TEST_MISSING_KEY"] = "1"
        app.launchArguments = ["-ofj-composer-demo", "interactive"]
        app.launch()
        let close = app.buttons["Dismiss notice"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
        app.buttons["Plan my next meal"].tap()
        app.buttons["assistant.send"].tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "Dismiss notice").count, 1)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
    }

    private func scrollToElement(_ element: XCUIElement) -> Bool {
        if element.exists && element.isHittable { return true }
        for _ in 0..<8 {
            app.swipeUp()
            if element.exists && element.isHittable { return true }
        }
        return element.exists
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let measuredApp = XCUIApplication()
            measuredApp.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
            measuredApp.launch()
        }
    }
}
