import XCTest

/// iPad Design A review flows. Opt-in only (`OFJ_IPAD_REVIEW=1`, set by the
/// branch-only iPad review workflow); every launch uses the Debug in-memory
/// fixture store, never a real journal. Each test is one recorded segment:
/// the workflow records the simulator while the test drives the real UI.
///
/// Assertions are soft (`continueAfterFailure = true`) so one missing element
/// does not truncate a recording; the result bundle still reports failures.
final class IPadDesignReviewTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["OFJ_IPAD_REVIEW"] == "1" else {
            throw XCTSkip("iPad design review recordings are an explicit CI action.")
        }
        continueAfterFailure = true
    }

    // MARK: - Segments

    /// Landscape: check remaining protein, trace it to meals, edit a serving,
    /// log a Shelf fit, change day, then visit every root and Settings.
    @MainActor
    func testA1LandscapeJourney() throws {
        launch(.landscapeLeft)
        hold(2.5)
        capture("a1-01-journal-landscape")

        // Remaining protein is visible beside the meals. Switch the per-meal
        // breakdown to carbs and back to protein.
        tap(id: "journal.overview.nutrient.macro_carbs")
        hold(1.6)
        tap(id: "journal.overview.nutrient.macro_protein")
        hold(1.6)
        capture("a1-02-protein-by-meal")
        tap(id: "journal.overview.meal.lunch")
        hold(1.8)

        // Select and edit a meal entry; the overview updates after Save.
        tapEntry(named: "Chicken rice bowl")
        XCTAssertTrue(app.navigationBars["Edit Entry"].waitForExistence(timeout: 8), "Edit Entry did not open")
        hold(1.4)
        capture("a1-03-edit-entry")
        replaceQuantity(with: "1.5")
        hold(1.4)
        capture("a1-04-edit-entry-quantity")
        app.navigationBars["Edit Entry"].buttons["Save"].tap()
        hold(2.2)
        capture("a1-05-journal-after-edit")

        // A Shelf fit opens the real log sheet with the suggested amount.
        let shelf = element("journal.overview.shelf")
        if shelf.waitForExistence(timeout: 4) {
            let log = shelf.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Log '")).firstMatch
            if log.waitForExistence(timeout: 3) {
                log.tap()
                if app.navigationBars["Log food"].waitForExistence(timeout: 8) {
                    hold(1.6)
                    capture("a1-06-shelf-log-sheet")
                    app.navigationBars["Log food"].buttons["Cancel"].tap()
                    hold(1.0)
                }
            }
        } else {
            XCTFail("Shelf fits card was not shown")
        }

        // Another day updates both columns.
        let yesterday = app.buttons["Tuesday, August 11, 2026"].firstMatch
        if yesterday.waitForExistence(timeout: 4) {
            yesterday.tap()
            hold(1.8)
            capture("a1-07-previous-day")
        } else {
            XCTFail("Previous day was not selectable")
        }
        tap(id: "journal.today")
        hold(1.2)

        openTab("Saved Foods")
        hold(1.8)
        capture("a1-08-food-bank")
        let avocado = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000002"].firstMatch
        if avocado.waitForExistence(timeout: 6) {
            avocado.tap()
            hold(1.8)
            capture("a1-09-food-bank-preview")
        } else {
            XCTFail("Saved Foods fixture row missing")
        }
        tap(id: "food-bank.preview.log")
        if app.navigationBars["Log food"].waitForExistence(timeout: 8) {
            hold(1.4)
            app.navigationBars["Log food"].buttons["Cancel"].tap()
            hold(1.0)
        }

        openTab("History")
        hold(2.0)
        capture("a1-10-history")
        let month = app.buttons["Month"].firstMatch
        if month.waitForExistence(timeout: 3) {
            month.tap()
            hold(1.6)
            capture("a1-11-history-month")
        }

        openTab("Assistant")
        hold(2.0)
        capture("a1-12-assistant")
        tap(id: "assistant.column.new")
        hold(1.6)
        capture("a1-12b-assistant-new-chat")
        let fixtureThread = element("assistant.column.thread.00000000-0000-4000-8000-000000002000")
        if fixtureThread.waitForExistence(timeout: 4) {
            fixtureThread.tap()
            hold(1.6)
        } else {
            XCTFail("Assistant thread column was not shown")
        }

        openTab("Journal")
        hold(1.2)
        tap(id: "journal.settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        hold(1.6)
        capture("a1-13-settings")
        tap(id: "settings.hub.goals")
        hold(1.6)
        capture("a1-14-settings-goals")
        goBack(from: "Goals & Meals")
        hold(1.0)
        goBack(from: "Settings")
        hold(1.8)
        XCTAssertTrue(element("journal.overview").waitForExistence(timeout: 6), "Back to the Journal overview")
        capture("a1-15-journal-return")
    }

    /// Portrait: goal tiles above meals, context cards after the meals, and
    /// the single-column variants of the other roots.
    @MainActor
    func testA2PortraitJourney() throws {
        launch(.portrait)
        hold(2.5)
        capture("a2-01-journal-portrait")
        tap(id: "journal.goal.macro_fat")
        hold(1.2)
        tap(id: "journal.goal.macro_protein")
        hold(1.0)
        app.swipeUp()
        hold(1.6)
        capture("a2-02-journal-portrait-context")
        app.swipeDown()
        hold(1.0)
        tapEntry(named: "Greek yogurt")
        if app.navigationBars["Edit Entry"].waitForExistence(timeout: 8) {
            hold(1.4)
            capture("a2-03-edit-entry-portrait")
            app.navigationBars["Edit Entry"].buttons["Cancel"].tap()
            hold(1.0)
        }

        openTab("Saved Foods")
        hold(1.8)
        capture("a2-04-food-bank-portrait")
        openTab("History")
        hold(1.8)
        capture("a2-05-history-portrait")
        openTab("Assistant")
        hold(1.8)
        capture("a2-06-assistant-portrait")
        openTab("Journal")
        hold(1.0)
        tap(id: "journal.settings")
        hold(1.6)
        capture("a2-07-settings-portrait")
        goBack(from: "Settings")
        hold(1.2)
    }

    /// Window change: open an entry, type a new serving, rotate to portrait
    /// and back. The same entry and typed draft must survive.
    @MainActor
    func testA3RotationKeepsDraft() throws {
        launch(.landscapeLeft)
        hold(1.8)
        let yesterday = app.buttons["Tuesday, August 11, 2026"].firstMatch
        if yesterday.waitForExistence(timeout: 4) { yesterday.tap() }
        hold(1.2)
        tapEntry(named: "Avocado toast")
        XCTAssertTrue(app.navigationBars["Edit Entry"].waitForExistence(timeout: 8))
        replaceQuantity(with: "2")
        hold(1.2)
        capture("a3-01-draft-landscape")
        XCUIDevice.shared.orientation = .portrait
        hold(2.2)
        capture("a3-02-draft-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        hold(2.2)
        capture("a3-03-draft-landscape-again")
        let field = quantityField()
        XCTAssertEqual(field.value as? String, "2", "The typed serving should survive rotation")
        XCTAssertTrue(app.navigationBars["Edit Entry"].exists, "The same editor stays open")
        app.navigationBars["Edit Entry"].buttons["Cancel"].tap()
        hold(1.4)
        XCTAssertTrue(app.buttons["journal.today"].exists, "The previously selected day is kept")
        capture("a3-04-same-day-after-cancel")
    }

    /// Debug harness: the app confined to a 390 pt compact-width canvas (a
    /// stand-in for a narrow Split View / Slide Over window).
    @MainActor
    func testA4NarrowWindowHarness() throws {
        launch(.landscapeLeft, environment: ["OFJ_IPAD_NARROW_HARNESS": "1"])
        hold(2.2)
        capture("a4-01-narrow-journal")
        tapEntry(named: "Chicken rice bowl")
        if app.navigationBars["Edit Entry"].waitForExistence(timeout: 8) {
            hold(1.4)
            capture("a4-02-narrow-edit")
            app.navigationBars["Edit Entry"].buttons["Cancel"].tap()
            hold(1.0)
        }
        openTab("Saved Foods")
        hold(1.6)
        capture("a4-03-narrow-food-bank")
        openTab("Assistant")
        hold(1.6)
        capture("a4-04-narrow-assistant")
        openTab("Journal")
        hold(1.2)
    }

    /// First Log on iPad: progress rail beside the step; log a practice meal
    /// with the real press-and-drag + button, go back via the rail (the
    /// practice entry survives), then targets and Assistant setup. Never finishes,
    /// so nothing is written.
    @MainActor
    func testA5FirstLogOnboarding() throws {
        launch(.landscapeLeft, arguments: ["-hasCompletedOnboarding", "NO"])
        hold(2.2)
        capture("a5-01-first-log-welcome")
        tap(id: "onboarding.start")
        hold(1.8)
        capture("a5-02-first-log-practice")

        let add = element("journal.add")
        if add.waitForExistence(timeout: 6) {
            add.press(forDuration: 0.1)
            hold(0.8)
            tap(id: "journal.action.foodbank")
            hold(1.4)
            capture("a5-03-first-log-sample-foods")
            tap(id: "onboarding.sample.yogurt")
            hold(1.4)
            capture("a5-04-first-log-log-food")
            tap(id: "onboarding.sample.add")
            hold(2.4)
            capture("a5-05-first-log-logged")
        } else {
            XCTFail("Practice + button missing")
        }

        tap(id: "onboarding.practice.continue")
        hold(1.8)
        capture("a5-06-first-log-targets")
        // Rail back to the practice step: the practice entry is still there.
        tap(id: "onboarding.step.1")
        hold(1.8)
        capture("a5-07-first-log-back-to-practice")
        tap(id: "onboarding.practice.continue")
        hold(1.4)
        tap(id: "onboarding.targets.continue")
        hold(1.8)
        capture("a5-08-first-log-assistant")
        XCUIDevice.shared.orientation = .portrait
        hold(2.2)
        capture("a5-09-first-log-portrait")
    }

    // MARK: - Helpers

    @MainActor
    private func launch(
        _ orientation: UIDeviceOrientation,
        environment: [String: String] = [:],
        arguments: [String] = []
    ) {
        XCUIDevice.shared.orientation = orientation
        app = XCUIApplication()
        app.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
        app.launchEnvironment["OFJ_SCREENSHOT_MODE"] = "1"
        app.launchEnvironment["OFJ_RECORD_MOTION"] = "1"
        app.launchEnvironment["OFJ_FIXTURE_SHELF"] = "1"
        app.launchEnvironment["TZ"] = "UTC"
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        if arguments.isEmpty {
            XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 20), "Journal did not load")
        }
    }

    private func hold(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func tap(id identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(identifier)
        guard target.waitForExistence(timeout: 6) else {
            XCTFail("Missing \(identifier)", file: file, line: line)
            return
        }
        target.tap()
    }

    private func tapEntry(named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
        guard row.waitForExistence(timeout: 6) else {
            XCTFail("Missing entry \(name)", file: file, line: line)
            return
        }
        row.tap()
    }

    private func quantityField() -> XCUIElement {
        let identified = app.textFields["edit-entry.quantity"].firstMatch
        if identified.exists { return identified }
        // The numeric field is a UIKit control; fall back to the Serving row's field.
        return app.cells.containing(.staticText, identifier: "Quantity").textFields.firstMatch
    }

    private func replaceQuantity(with text: String) {
        let field = quantityField()
        guard field.waitForExistence(timeout: 5) else {
            XCTFail("Quantity field not found")
            return
        }
        field.tap()
        let current = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: max(4, current.count + 2)) + text)
    }

    private func openTab(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let tabBarButton = app.tabBars.buttons[title].firstMatch
        if tabBarButton.waitForExistence(timeout: 2), tabBarButton.isHittable {
            tabBarButton.tap()
            return
        }
        let candidates = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title))
        for index in 0..<min(candidates.count, 6) {
            let candidate = candidates.element(boundBy: index)
            if candidate.isHittable {
                candidate.tap()
                return
            }
        }
        XCTFail("Could not open the \(title) tab", file: file, line: line)
    }

    /// iPad puts the floating tab bar inside the navigation bar, so "first
    /// button" is not the back button. Use the system back button identity.
    private func goBack(from title: String, file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars[title].firstMatch
        let back = bar.buttons["BackButton"].firstMatch
        if back.waitForExistence(timeout: 3) {
            back.tap()
            return
        }
        let labeled = bar.buttons.matching(NSPredicate(format: "label IN %@", ["Back", "Settings", "August 2026"])).firstMatch
        if labeled.exists {
            labeled.tap()
            return
        }
        XCTFail("No back button on \(title)", file: file, line: line)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "ofjipad--\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
