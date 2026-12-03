import XCTest

/// Opt-in native interaction recordings in the same isolated Debug screenshot
/// store as the standard gallery, with real motion and a non-default accent.
extension ScreenshotTests {
    static let journalInteractionScreens: Set<String> = [
        "journal-edit-swipe", "journal-delete-swipe", "journal-entry-menu",
        "journal-nutrition", "journal-nutrition-return"
    ]

    @MainActor
    func captureJournalInteraction(
        _ screen: String,
        in app: XCUIApplication,
        capture: (String) -> Void
    ) {
        // No fixture writes leak into the standard gallery or subsequent routes.
        app.terminate()
        app.launchEnvironment["OFJ_FIXTURE_ACCENT_THEME"] = "berryPurple"
        app.launchEnvironment["OFJ_RECORD_MOTION"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 15))

        func entry() -> XCUIElement {
            let row = app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@", "Berry yogurt bowl,"
            )).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            XCTAssertTrue(row.isHittable)
            return row
        }

        func revealSwipe(on row: XCUIElement, leading: Bool) {
            // A controlled partial drag, not a full swipe, so native buttons
            // remain visible for capture without immediately firing Delete.
            let start = row.coordinate(withNormalizedOffset: CGVector(dx: leading ? 0.20 : 0.80, dy: 0.5))
            let end = row.coordinate(withNormalizedOffset: CGVector(dx: leading ? 0.55 : 0.50, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }

        func selectEdit() {
            let edit = app.buttons["Edit"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5))
            edit.tap()
            let editor = app.navigationBars["Edit Entry"]
            XCTAssertTrue(editor.waitForExistence(timeout: 8))
            editor.buttons["Cancel"].tap()
            XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 8))
        }

        switch screen {
        case "journal-edit-swipe":
            revealSwipe(on: entry(), leading: true)
            XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout: 5))
            capture(screen)
            selectEdit()

        case "journal-delete-swipe":
            let row = entry()
            revealSwipe(on: row, leading: false)
            let delete = app.buttons["Delete"].firstMatch
            XCTAssertTrue(delete.waitForExistence(timeout: 5))
            capture(screen)
            // Synthetic in-memory row only. Confirm the destructive action
            // remains functional without changing the neighboring entry.
            delete.tap()
            XCTAssertTrue(row.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@", "Avocado toast,"
            )).firstMatch.exists)

        case "journal-entry-menu":
            entry().press(forDuration: 1)
            XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Save Food"].firstMatch.exists)
            XCTAssertTrue(app.buttons["Delete"].firstMatch.exists)
            capture(screen)
            selectEdit()

        case "journal-nutrition", "journal-nutrition-return":
            // Start on an earlier fixture day to prove pop preserves selection.
            let priorDay = app.buttons["Tuesday, August 11, 2026"].firstMatch
            XCTAssertTrue(priorDay.waitForExistence(timeout: 8))
            priorDay.tap()
            let today = app.buttons["journal.today"]
            XCTAssertTrue(today.waitForExistence(timeout: 6))

            let summary = app.descendants(matching: .any)["journal.nutrition"].firstMatch
            func pushNutrition() {
                XCTAssertTrue(summary.waitForExistence(timeout: 8))
                // Tap the calorie headline, not a configurable empty-ring button.
                summary.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.17)).tap()
                XCTAssertTrue(app.navigationBars["Nutrition"].waitForExistence(timeout: 8))
                XCTAssertTrue(app.staticTexts["Aug 11"].firstMatch.waitForExistence(timeout: 5))
            }

            pushNutrition()
            if screen == "journal-nutrition" { capture(screen) }
            let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.003, dy: 0.50))
            let destination = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.50))
            edge.press(forDuration: 0.05, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.1)
            XCTAssertTrue(today.waitForExistence(timeout: 8), "The native leading-edge pop must return to Journal")
            XCTAssertTrue(summary.waitForExistence(timeout: 5))
            XCTAssertTrue(priorDay.isSelected)
            if screen == "journal-nutrition-return" { capture(screen) }

            // Also verify the visible system Back button on a second push.
            pushNutrition()
            app.navigationBars["Nutrition"].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(today.waitForExistence(timeout: 8))
            XCTAssertTrue(priorDay.isSelected)

        default:
            XCTFail("Unknown Journal interaction screenshot: \(screen)")
        }
    }
}
