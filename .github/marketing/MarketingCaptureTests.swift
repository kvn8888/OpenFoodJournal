import XCTest

/// App Store marketing source captures. Opt-in only (`OFJ_MARKETING_CAPTURE=1`,
/// set by `.github/workflows/marketing-captures.yml`). The workflow copies this
/// file into an untouched checkout of the candidate revision, so the app
/// sources under test stay byte-identical to that revision.
///
/// Every launch uses the Debug in-memory screenshot fixture (synthetic data,
/// fixed 12 August 2026 presentation date). Nothing is written to a real
/// journal, no provider is called, and First Log never finishes.
///
/// Captures are full-display `XCUIScreen` screenshots. They are exported
/// without any pixel edit; the composition step only scales and places them.
final class MarketingCaptureTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["OFJ_MARKETING_CAPTURE"] == "1" else {
            throw XCTSkip("Marketing captures are an explicit CI action.")
        }
        continueAfterFailure = true
    }

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    // MARK: - Main app

    /// iPad marketing frames are 13-inch portrait (1032 pt): the native
    /// sidebar-adaptable TabView shows all four top tabs with the sidebar
    /// closed, and Design A's wide split layout still applies (>= 900 pt).
    @MainActor
    func testMainSurfaces() throws {
        launch(.portrait)
        settle(2.5)
        if isPad { assertTopTabsWithoutSidebar("journal") }
        capture("journal")

        if isPad {
            // Overview column: trace remaining protein to the meal that supplied it.
            tap(id: "journal.overview.meal.lunch")
            settle(1.6)
            capture("journal-protein-by-meal")

            // A Shelf fit opens the real Log food sheet with the suggested amount.
            let shelf = element("journal.overview.shelf")
            if shelf.waitForExistence(timeout: 5) {
                let log = shelf.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Log '")).firstMatch
                if log.waitForExistence(timeout: 4) {
                    log.tap()
                    if app.navigationBars["Log food"].waitForExistence(timeout: 8) {
                        settle(1.6)
                        capture("journal-shelf-log")
                        app.navigationBars["Log food"].buttons["Cancel"].tap()
                        settle(1.2)
                    } else { XCTFail("Shelf Log did not open Log food") }
                }
            } else {
                XCTFail("Shelf fits card was not shown")
            }
        } else {
            app.swipeUp()
            settle(1.6)
            capture("journal-scrolled")
            app.swipeDown()
            settle(1.0)
        }

        openTab("Saved Foods")
        settle(2.0)
        capture("saved-foods")
        let avocado = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000002"].firstMatch
        if avocado.waitForExistence(timeout: 8) {
            avocado.tap()
            settle(1.8)
            if isPad {
                capture("saved-foods-preview")
                tap(id: "food-bank.preview.log")
            }
            if app.navigationBars["Log food"].waitForExistence(timeout: 8) {
                settle(1.6)
                capture("log-food")
                app.navigationBars["Log food"].buttons["Cancel"].tap()
                settle(1.2)
            } else { XCTFail("Log food did not open from Saved Foods") }
        } else {
            XCTFail("Saved Foods fixture row missing")
        }

        openTab("History")
        settle(2.0)
        capture("history")
        let month = app.buttons["Month"].firstMatch
        if month.waitForExistence(timeout: 4) {
            month.tap()
            settle(1.6)
            capture("history-month")
        }

        openTab("Assistant")
        settle(2.2)
        capture("assistant")

        openTab("Journal")
        settle(1.4)
        tap(id: "journal.settings")
        if app.navigationBars["Settings"].waitForExistence(timeout: 8) {
            settle(1.6)
            capture("settings")
            let ai = element("settings.hub.ai")
            for _ in 0..<3 where !(ai.exists && ai.isHittable) { app.swipeUp() }
            if ai.waitForExistence(timeout: 5) {
                ai.tap()
                settle(1.8)
                capture("settings-ai")
            }
        } else {
            XCTFail("Settings did not open")
        }

    }

    /// Landscape alternates with the tab sidebar collapsed to top tabs, using
    /// the system sidebar toggle (no app change). Assistant is not captured:
    /// at full-screen 13-inch widths it always shows the thread column.
    @MainActor
    func testPadLandscapeTopTabs() throws {
        guard isPad else { throw XCTSkip("iPad only") }
        launch(.landscapeLeft)
        settle(2.5)
        collapseSidebar()
        settle(1.6)
        assertTopTabsWithoutSidebar("land-journal")
        capture("land-journal")
        openTab("Saved Foods")
        settle(1.8)
        let avocado = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000002"].firstMatch
        if avocado.waitForExistence(timeout: 8) {
            avocado.tap()
            settle(1.8)
        }
        assertTopTabsWithoutSidebar("land-saved-foods-preview")
        capture("land-saved-foods-preview")
        openTab("History")
        settle(2.0)
        assertTopTabsWithoutSidebar("land-history")
        capture("land-history")
    }

    @MainActor
    private func collapseSidebar() {
        for label in ["Hide Sidebar", "Hide sidebar", "Toggle Sidebar", "Sidebar"] {
            let button = app.buttons[label].firstMatch
            if button.exists, button.isHittable {
                button.tap()
                settle(1.2)
                if topTabsVisible() { return }
            }
        }
        // Standard iPadOS sidebar toggle shortcut.
        app.typeKey("s", modifierFlags: [.command, .control])
        settle(1.2)
        if topTabsVisible() { return }
        let labels = app.buttons.allElementsBoundByIndex.prefix(30).map { "\($0.label)|\($0.identifier)" }
        XCTFail("Could not collapse the sidebar. Buttons: \(labels)")
        capture("debug-sidebar")
    }

    /// True when all four root tabs are hittable in one horizontal row (top
    /// tabs). Sidebar rows stack about 50 pt apart, so their centres spread
    /// well under 220 pt along the stacking axis. XCUI frames may be reported
    /// in portrait coordinates while landscape, so either axis may be the row.
    private func topTabsVisible() -> Bool {
        let titles = ["Journal", "Saved Foods", "History", "Assistant"]
        var centers: [CGPoint] = []
        for title in titles {
            let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title))
            let hit = (0..<min(matches.count, 8)).map { matches.element(boundBy: $0) }.first { $0.isHittable }
            guard let hit else { return false }
            centers.append(CGPoint(x: hit.frame.midX, y: hit.frame.midY))
        }
        let xs = centers.map(\.x), ys = centers.map(\.y)
        let spreadX = xs.max()! - xs.min()!, spreadY = ys.max()! - ys.min()!
        return (spreadY < 12 && spreadX > 220) || (spreadX < 12 && spreadY > 220)
    }

    private func assertTopTabsWithoutSidebar(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(topTabsVisible(), "\(name): expected four top tabs and a closed sidebar", file: file, line: line)
    }

    // MARK: - First Log

    @MainActor
    func testFirstLog() throws {
        launch(.portrait, arguments: ["-hasCompletedOnboarding", "NO"])
        settle(2.5)
        capture("firstlog-welcome")
        tap(id: "onboarding.start")
        settle(1.8)
        capture("firstlog-practice")

        let add = element("journal.add")
        if add.waitForExistence(timeout: 8) {
            add.press(forDuration: 0.1)
            settle(0.8)
            tap(id: "journal.action.foodbank")
            settle(1.6)
            capture("firstlog-sample-foods")
            tap(id: "onboarding.sample.yogurt")
            settle(1.6)
            capture("firstlog-log-food")
            tap(id: "onboarding.sample.add")
            settle(2.4)
            capture("firstlog-logged")
        } else {
            XCTFail("Practice + button missing")
        }

        tap(id: "onboarding.practice.continue")
        settle(1.8)
        capture("firstlog-targets")
        tap(id: "onboarding.targets.continue")
        settle(2.0)
        capture("firstlog-assistant-setup")
        // Never tap Start Journaling: nothing from practice is persisted.
    }

    // MARK: - Helpers

    @MainActor
    private func launch(_ orientation: UIDeviceOrientation, arguments: [String] = []) {
        XCUIDevice.shared.orientation = orientation
        app = XCUIApplication()
        app.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
        app.launchEnvironment["OFJ_SCREENSHOT_MODE"] = "1"
        app.launchEnvironment["OFJ_FIXTURE_SHELF"] = "1"
        app.launchEnvironment["TZ"] = "UTC"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        if arguments.isEmpty {
            XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 30), "Journal did not load")
        }
        XCUIDevice.shared.orientation = orientation
    }

    private func settle(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func tap(id identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(identifier)
        guard target.waitForExistence(timeout: 8) else {
            XCTFail("Missing \(identifier)", file: file, line: line)
            return
        }
        target.tap()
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

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "ofjmkt--\(isPad ? "pad" : "phone")--\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
