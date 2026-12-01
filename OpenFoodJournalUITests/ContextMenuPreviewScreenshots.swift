import XCTest

/// Opt-in captures taken while a long-press menu is open, so the lifted
/// preview (its shape, its platter, what it includes) is reviewable from CI
/// without a device recording. The preview only exists while the menu is up,
/// which static gallery screens and existence assertions never show.
extension ScreenshotTests {
    static let contextMenuPreviewScreens: Set<String> = [
        "journal-summary-menu", "assistant-photo-menu", "assistant-bubble-menu"
    ]

    /// Time for the lift animation to settle before capturing.
    private static let menuSettle: TimeInterval = 0.8

    @MainActor
    func captureContextMenuPreview(
        _ screen: String,
        in app: XCUIApplication,
        capture: (String) -> Void
    ) {
        func settle() {
            RunLoop.current.run(until: Date().addingTimeInterval(Self.menuSettle))
        }

        func dismissMenu(_ action: XCUIElement) {
            // Tap outside the menu; the system dismisses without forwarding it.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            XCTAssertTrue(action.waitForNonExistence(timeout: 5), "The context menu did not dismiss")
        }

        switch screen {
        case "journal-summary-menu":
            // Fresh process: the isolated screenshot fixture store and its
            // populated summary card, with no state from earlier routes.
            app.terminate()
            app.launch()
            XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 15))
            let summary = app.descendants(matching: .any)["journal.nutrition"].firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 10))
            // Press the calorie headline, not a ring (rings are their own buttons).
            summary.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.17)).press(forDuration: 1.0)
            let edit = app.buttons["Edit Tracked Nutrients"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5), "Long press must open the summary card menu")
            settle()
            capture(screen)
            dismissMenu(edit)

        case "assistant-photo-menu", "assistant-bubble-menu":
            // The Debug menu-review transcript: a user message with two photos
            // above a wider text bubble, the layout that once lifted as one
            // white block. In-memory UI-test store; no provider request.
            let savedEnvironment = app.launchEnvironment
            let savedArguments = app.launchArguments
            defer {
                app.launchEnvironment = savedEnvironment
                app.launchArguments = savedArguments
            }
            app.terminate()
            app.launchEnvironment.removeValue(forKey: "OFJ_SCREENSHOT_MODE")
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_ACCENT_THEME")
            app.launchArguments += ["-ofj-composer-demo", "menuReview"]
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))

            if screen == "assistant-photo-menu" {
                let photo = app.buttons["Sent photo"].firstMatch
                XCTAssertTrue(photo.waitForExistence(timeout: 10), "Missing the review transcript's sent photo")
                photo.press(forDuration: 1.0)
            } else {
                let text = app.staticTexts["Here are two photos of my bowl. What should I add to the journal?"].firstMatch
                XCTAssertTrue(text.waitForExistence(timeout: 10), "Missing the review transcript's user bubble")
                // Press inside the bubble's padding, beside the selectable text.
                text.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: -6, dy: -4))
                    .press(forDuration: 1.0)
            }
            let edit = app.buttons["Edit Message"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5), "Long press must open the message menu")
            XCTAssertTrue(app.buttons["Copy"].firstMatch.exists)
            settle()
            capture(screen)
            dismissMenu(edit)
            app.terminate()

        default:
            XCTFail("Unknown context menu preview screenshot: \(screen)")
        }
    }
}
