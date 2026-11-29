import XCTest

/// iPad Design B (browse and edit) review flows. Opt-in only
/// (`OFJ_IPAD_REVIEW=1`, set by the branch-only iPad review workflow); every
/// launch uses the Debug in-memory fixture store, never a real journal. Each
/// test is one recorded segment: the workflow records the simulator while
/// the test drives the real UI. The tasks mirror Design A's segments so the
/// two proposals can be compared task for task.
///
/// Assertions are soft (`continueAfterFailure = true`) so one missing element
/// does not truncate a recording; the result bundle still reports failures.
final class IPadDesignBReviewTests: XCTestCase {
    private var app: XCUIApplication!

    // Fixture identities (ScreenshotFixtures): foods 1–6, threads 2000+.
    private let avocadoToast = "00000000-0000-4000-8000-000000000002"
    private let greekYogurt = "00000000-0000-4000-8000-000000000004"
    private let berryBowl = "00000000-0000-4000-8000-000000000001"
    private let proteinThread = "00000000-0000-4000-8000-000000002110"
    private let todayThread = "00000000-0000-4000-8000-000000002000"

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["OFJ_IPAD_REVIEW"] == "1" else {
            throw XCTSkip("iPad design review recordings are an explicit CI action.")
        }
        continueAfterFailure = true
    }

    // MARK: - B1 landscape journey (same tasks as A1)

    @MainActor
    func testB1LandscapeJourney() throws {
        launch(.landscapeLeft)
        hold(2.5)
        capture("b1-01-journal-landscape")

        // Select a serving: it opens beside its meal, not in a sheet.
        tapEntry(named: "Chicken rice bowl")
        XCTAssertTrue(element("journal.inspector").waitForExistence(timeout: 6), "Serving inspector did not open")
        hold(1.6)
        capture("b1-02-serving-beside-meal")

        // Touch: + raises the serving; meal, day calories and day protein
        // show before → after while the list stays in view.
        tap(id: "journal.inspector.increase")
        hold(1.6)
        capture("b1-03-serving-change-in-context")
        tap(id: "journal.inspector.save")
        hold(1.8)
        XCTAssertFalse(element("journal.inspector.change").exists, "Saved serving should be clean")
        capture("b1-04-saved-row-stays-selected")

        // Keyboard: ⌥⌘↓ moves the selection to the next entry.
        app.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [.command, .option])
        hold(1.6)
        capture("b1-05-keyboard-next-entry")

        // Another day: the selection belongs to its day and clears.
        let yesterday = app.buttons["Tuesday, August 11, 2026"].firstMatch
        if yesterday.waitForExistence(timeout: 4) {
            yesterday.tap()
            hold(1.8)
            capture("b1-06-previous-day")
        } else {
            XCTFail("Previous day was not selectable")
        }
        tap(id: "journal.today")
        hold(1.2)

        // Food Bank: a saved food beside its results; search keeps it open.
        openTab("Saved Foods")
        hold(1.8)
        capture("b1-07-food-bank")
        tap(id: "food-bank.food.\(avocadoToast)")
        hold(1.6)
        capture("b1-08-food-beside-results")
        let search = searchField()
        if search.waitForExistence(timeout: 4) {
            search.tap()
            search.typeText("yog")
            hold(1.6)
            capture("b1-09-search-keeps-food-open")
            tap(id: "food-bank.food.\(greekYogurt)")
            hold(1.6)
            capture("b1-10-search-result-selected")
        } else {
            XCTFail("Food Bank search field missing")
        }
        tap(id: "food-bank.inspector.log")
        if app.navigationBars["Log food"].waitForExistence(timeout: 8) {
            hold(1.4)
            capture("b1-11-log-a-serving-sheet")
            app.navigationBars["Log food"].buttons["Cancel"].tap()
            hold(1.0)
        } else {
            XCTFail("Log a Serving did not open Log food")
        }

        // History: the selected day beside the calendar.
        openTab("History")
        hold(2.0)
        capture("b1-12-history-day-beside-calendar")
        app.typeKey(XCUIKeyboardKey.leftArrow, modifierFlags: [.command, .option])
        hold(1.6)
        capture("b1-13-history-previous-day")
        let month = app.buttons["Month"].firstMatch
        if month.waitForExistence(timeout: 3) {
            month.tap()
            hold(1.6)
            capture("b1-14-history-month")
        }
        // A food in the day opens beside its meal in the Journal.
        tap(id: "history.day.entry")
        hold(2.2)
        XCTAssertTrue(element("journal.inspector").waitForExistence(timeout: 6), "Open in Journal should select the entry")
        capture("b1-15-open-in-journal")

        // Assistant: threads beside the transcript and composer.
        openTab("Assistant")
        hold(2.0)
        capture("b1-16-assistant-threads")
        tap(id: "assistant.threads.row.\(proteinThread)")
        hold(1.6)
        capture("b1-17-assistant-thread-actions")
        tap(id: "assistant.threads.new")
        hold(1.6)
        capture("b1-18-assistant-new-chat")
        tap(id: "assistant.threads.row.\(todayThread)")
        hold(1.4)

        // Settings from Journal's gear: index beside the form, keyboard up.
        openTab("Journal")
        hold(1.2)
        tap(id: "journal.settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        hold(1.6)
        capture("b1-19-settings-index-beside-form")
        tap(id: "settings.hub.ai")
        hold(1.4)
        capture("b1-20-settings-ai")
        tap(id: "settings.hub.goals")
        hold(1.4)
        let protein = app.textFields["settings.goal.protein"].firstMatch
        if protein.waitForExistence(timeout: 4) {
            protein.tap()
            hold(1.6)
            capture("b1-21-settings-form-keyboard")
            app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
            hold(0.8)
        } else {
            XCTFail("Protein goal field missing")
        }
        goBack(from: "Settings")
        hold(1.8)
        XCTAssertTrue(element("journal.inspector").waitForExistence(timeout: 6),
                      "Returning from Settings keeps the Journal date and selection")
        capture("b1-22-journal-return-same-selection")
    }

    // MARK: - B2 portrait journey (same tasks as A2)

    @MainActor
    func testB2PortraitJourney() throws {
        launch(.portrait)
        hold(2.5)
        capture("b2-01-journal-portrait")
        tapEntry(named: "Greek yogurt")
        XCTAssertTrue(element("journal.inspector").waitForExistence(timeout: 6))
        hold(1.6)
        capture("b2-02-portrait-pane-opens")
        tap(id: "journal.inspector.decrease")
        hold(1.2)
        capture("b2-03-portrait-serving-draft")
        tap(id: "journal.inspector.revert")
        hold(0.8)
        tap(id: "journal.inspector.close")
        hold(1.4)
        capture("b2-04-portrait-pane-closed")

        openTab("Saved Foods")
        hold(1.8)
        capture("b2-05-food-bank-portrait")
        tap(id: "food-bank.food.\(avocadoToast)")
        hold(1.6)
        capture("b2-06-food-bank-portrait-pane")
        tap(id: "food-bank.inspector.close")
        hold(1.0)

        openTab("History")
        hold(1.8)
        capture("b2-07-history-portrait")
        openTab("Assistant")
        hold(1.8)
        capture("b2-08-assistant-portrait")
        tap(id: "assistant.sidebar.open")
        hold(1.6)
        capture("b2-09-assistant-portrait-history")
        let thread = element("assistant.sidebar.thread")
        if thread.waitForExistence(timeout: 3) { thread.tap() }
        hold(1.2)

        openTab("Journal")
        hold(1.0)
        tap(id: "journal.settings")
        hold(1.6)
        capture("b2-10-settings-portrait")
        tap(id: "settings.hub.goals")
        hold(1.4)
        capture("b2-11-settings-goals-portrait")
        goBack(from: "Goals & Meals")
        hold(1.0)
        goBack(from: "Settings")
        hold(1.2)
    }

    // MARK: - B3 window changes keep the draft (A3 + harness)

    /// Type a serving with the keyboard, rotate (real window change), then
    /// narrow and widen with the Debug harness: the same entry and typed
    /// draft move between the side pane and a pushed page. ⌘S saves.
    @MainActor
    func testB3WindowChangesKeepDraft() throws {
        launch(.landscapeLeft, environment: ["OFJ_IPAD_NARROW_HARNESS": "toggle", "OFJ_FIXTURE_STRESS": "1"])
        hold(1.8)
        tapEntry(named: "Avocado toast")
        XCTAssertTrue(element("journal.inspector").waitForExistence(timeout: 6))
        let field = quantityField()
        if field.waitForExistence(timeout: 4) {
            field.tap()
            hold(0.6)
            field.typeText("2")
        } else {
            XCTFail("Quantity field missing")
        }
        hold(1.4)
        capture("b3-01-draft-landscape-keyboard")

        rotate(.portrait)
        hold(2.4)
        capture("b3-02-draft-portrait")
        XCTAssertEqual(quantityField().value as? String, "2", "Draft survives rotation to portrait")
        rotate(.landscapeLeft)
        hold(2.4)
        capture("b3-03-draft-landscape-again")
        XCTAssertEqual(quantityField().value as? String, "2", "Draft survives rotation back")

        // Harness approximation of a narrow window: the pane becomes a page.
        tap(id: "harness.narrow.toggle")
        hold(2.4)
        capture("b3-04-narrow-pushed-same-draft")
        XCTAssertEqual(quantityField().value as? String, "2", "Draft survives narrowing")
        goBack(from: "Avocado toast")
        hold(1.6)
        capture("b3-05-narrow-back-edited-row")
        tap(id: "harness.widen")
        hold(2.4)
        capture("b3-06-widened-pane-same-draft")
        XCTAssertEqual(quantityField().value as? String, "2", "Draft survives widening")

        // Keyboard commit, then focus stays on the saved row.
        app.typeKey("s", modifierFlags: .command)
        hold(1.8)
        XCTAssertFalse(element("journal.inspector.change").exists, "⌘S saved the serving")
        capture("b3-07-command-s-saved")

        // Stress: long food name and missing micronutrients.
        tapEntry(named: "Slow-roasted lemon garlic chicken thigh")
        hold(1.6)
        capture("b3-08-long-name-pane")
        tap(id: "harness.narrow.toggle")
        hold(2.2)
        capture("b3-09-long-name-narrow")
        tap(id: "harness.widen")
        hold(1.6)
    }

    // MARK: - B4 narrow window harness (same tasks as A4)

    @MainActor
    func testB4NarrowWindowHarness() throws {
        launch(.landscapeLeft, environment: ["OFJ_IPAD_NARROW_HARNESS": "1"])
        hold(2.2)
        capture("b4-01-narrow-journal")
        tapEntry(named: "Chicken rice bowl")
        hold(1.8)
        capture("b4-02-narrow-pushed-serving")
        goBack(from: "Chicken rice bowl")
        hold(1.4)
        capture("b4-03-narrow-back-keeps-selection")

        openTab("Saved Foods")
        hold(1.6)
        let search = searchField()
        if search.waitForExistence(timeout: 4) {
            search.tap()
            search.typeText("bowl")
            hold(1.2)
        }
        tap(id: "food-bank.food.\(berryBowl)")
        hold(1.8)
        capture("b4-04-narrow-food-page")
        goBack(from: "Berry yogurt bowl")
        hold(1.4)
        capture("b4-05-narrow-back-keeps-query")

        openTab("Assistant")
        hold(1.6)
        capture("b4-06-narrow-assistant")
        openTab("Journal")
        hold(1.2)
    }

    // MARK: - B5 First Log on iPad (same tasks as A5)

    /// The practice step pairs the coach with the real iPad Add menu; the
    /// logged practice entry opens selected so its serving can change. Never
    /// finishes, so nothing is written.
    @MainActor
    func testB5FirstLogOnboarding() throws {
        launch(.landscapeLeft, arguments: ["-hasCompletedOnboarding", "NO"])
        hold(2.2)
        capture("b5-01-first-log-welcome")
        tap(id: "onboarding.start")
        hold(1.8)
        capture("b5-02-practice-beside-add")

        tap(id: "journal.addMenu")
        hold(1.2)
        capture("b5-03-toolbar-add-menu")
        tapMenuItem("Saved Foods", identifier: "journal.addMenu.foodBank")
        hold(1.4)
        capture("b5-04-sample-foods")
        tap(id: "onboarding.sample.yogurt")
        hold(1.4)
        tap(id: "onboarding.sample.add")
        hold(2.4)
        capture("b5-05-logged-selected")
        let stepper = app.steppers["onboarding.practice.servings"].firstMatch
        if stepper.waitForExistence(timeout: 4) {
            stepper.buttons.element(boundBy: 1).tap()
            hold(1.4)
            capture("b5-06-practice-serving-changed")
        } else {
            XCTFail("Practice serving stepper missing")
        }

        tap(id: "onboarding.practice.continue")
        hold(1.8)
        capture("b5-07-targets")
        goBack(from: "Daily Targets")
        hold(1.6)
        capture("b5-08-back-practice-kept")
        tap(id: "onboarding.practice.continue")
        hold(1.4)
        tap(id: "onboarding.targets.continue")
        hold(1.8)
        capture("b5-09-assistant-provider")
        rotate(.portrait)
        hold(2.2)
        capture("b5-10-portrait")
    }

    // MARK: - B6 staged photo survives resize

    @MainActor
    func testB6StagedPhotoSurvivesRotation() throws {
        launch(.landscapeLeft, arguments: ["-ofj-fixture-scan-handoff", "label"])
        hold(3.5)
        capture("b6-01-staged-photos-landscape")
        let input = app.textViews["assistant.input"].exists ? app.textViews["assistant.input"] : app.textFields["assistant.input"]
        if input.waitForExistence(timeout: 4) {
            input.tap()
            input.typeText("Is this a good snack?")
            hold(1.2)
            capture("b6-02-draft-with-photos")
        } else {
            XCTFail("Composer input missing")
        }
        rotate(.portrait)
        hold(2.4)
        capture("b6-03-portrait-photos-and-draft-kept")
        rotate(.landscapeLeft)
        hold(2.4)
        capture("b6-04-landscape-again")
        XCTAssertTrue((input.value as? String ?? "").contains("good snack"), "Draft survives rotation")
    }

    // MARK: - Helpers

    @MainActor
    private func launch(
        _ orientation: UIDeviceOrientation,
        environment: [String: String] = [:],
        arguments: [String] = []
    ) {
        rotate(orientation)
        app = XCUIApplication()
        app.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
        app.launchEnvironment["OFJ_SCREENSHOT_MODE"] = "1"
        app.launchEnvironment["OFJ_RECORD_MOTION"] = "1"
        app.launchEnvironment["OFJ_FIXTURE_SHELF"] = "1"
        app.launchEnvironment["OFJ_FIXTURE_THREADS"] = "1"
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

    /// Rotates the simulator (a real interface-orientation change) and logs
    /// a wall-clock marker so the review script can turn each interval of
    /// the portrait-framebuffer recording upright.
    private func rotate(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let name = orientation == .portrait ? "portrait" : "landscape"
        print("OFJ-ORIENTATION \(String(format: "%.3f", Date().timeIntervalSince1970)) \(name)")
    }

    private func hold(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func tap(id identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        var target = element(identifier)
        if !target.waitForExistence(timeout: 6), identifier.hasPrefix("harness.") {
            // Harness controls: fall back to their visible labels.
            let label = identifier == "harness.widen" ? "Restore full width" : "Harness: narrow to 390 pt"
            target = app.buttons[label].firstMatch
        }
        guard target.waitForExistence(timeout: 2) else {
            XCTFail("Missing \(identifier)", file: file, line: line)
            return
        }
        target.tap()
    }

    private func tapEntry(named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        // Rows below the fold are not in the hierarchy until scrolled to.
        var swipes = 0
        while !row.waitForExistence(timeout: swipes == 0 ? 4 : 1.5) && swipes < 4 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35)))
            swipes += 1
        }
        guard row.exists else {
            XCTFail("Missing entry \(name)", file: file, line: line)
            return
        }
        row.tap()
    }

    private func tapMenuItem(_ title: String, identifier: String) {
        let identified = app.buttons[identifier].firstMatch
        if identified.waitForExistence(timeout: 2) {
            identified.tap()
            return
        }
        let candidates = app.buttons.matching(NSPredicate(format: "label == %@", title)).allElementsBoundByIndex
        if let item = candidates.last(where: { $0.isHittable }) {
            item.tap()
        } else {
            XCTFail("Menu item \(title) missing")
        }
    }

    /// iPad collapses `.searchable` into a toolbar Search button.
    private func searchField() -> XCUIElement {
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 2) { return field }
        let button = app.navigationBars.buttons["Search"].firstMatch
        if button.waitForExistence(timeout: 2) { button.tap() }
        return app.searchFields.firstMatch
    }

    private func quantityField() -> XCUIElement {
        app.textFields["journal.inspector.quantity"].firstMatch
    }

    private func openTab(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        // An active iPad toolbar search takes the place of the top tab bar.
        let search = app.searchFields.firstMatch
        if search.exists, !app.tabBars.buttons[title].firstMatch.isHittable {
            let clear = search.buttons.firstMatch
            if clear.exists { clear.tap() }
            app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
            hold(0.8)
        }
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
        let labeled = bar.buttons.matching(NSPredicate(format: "label IN %@",
                                                       ["Back", "Settings", "August 2026", "Saved Foods", "Practice"])).firstMatch
        if labeled.exists {
            labeled.tap()
            return
        }
        let anyBack = app.navigationBars.buttons["BackButton"].firstMatch
        if anyBack.exists {
            anyBack.tap()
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
