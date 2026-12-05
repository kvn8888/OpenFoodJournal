// OpenFoodJournal — Assistant saved prompts and custom instructions UI flow
//
// Runs against the in-memory UI-test store and the local scripted model
// proxy; nothing leaves the simulator. Screenshots named `ofjuat--*` are
// attached for UAT review.

import XCTest
import UIKit

final class AssistantSavedPromptsUITests: XCTestCase {
    private var app: XCUIApplication!
    private let sample = "Track 🥑 avocado toast\nwith oat milk 🧋 — café"
    private let flattenedSample = "Track 🥑 avocado toast with oat milk 🧋 — café"

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
        app.launchArguments = ["-ofj-composer-demo", "interactive"]
    }

    @MainActor
    func testTapOutsideAfterSavingSelectionDismissesKeyboard() throws {
        app.launch()
        let input = app.textViews["assistant.input"]
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("Lunch ideas")
        selectAll(in: input)
        try XCTUnwrap(editMenuItem("Save as Prompt", timeout: 4)).tap()
        let saved = app.buttons["assistant.saved-prompt.0"]
        XCTAssertTrue(saved.waitForExistence(timeout: 4))
        XCTAssertTrue(keyboard.exists)
        let editingFrame = input.frame
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.2)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        let reappeared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == 1"), object: keyboard)
        reappeared.isInverted = true
        XCTAssertEqual(XCTWaiter().wait(for: [reappeared], timeout: 1), .completed)
        XCTAssertGreaterThan(input.frame.midY, editingFrame.midY)
        XCTAssertEqual(input.value as? String, "Lunch ideas")
        XCTAssertEqual(saved.label, "Lunch ideas")
        input.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
    }

    @MainActor
    func test1SelectionSaveEditReorderReuseAndPersistence() throws {
        app.launch()
        let input = app.textViews["assistant.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 10), app.debugDescription)
        capture("01-resting-composer")
        recordRestingGap()

        // Clipboard paste of multiline emoji text into the real field.
        input.tap()
        pasteOrType(sample, into: input)
        XCTAssertEqual(input.value as? String, sample)
        recordKeyboardGap(input)
        capture("02-draft-with-keyboard")

        // Native edit menu: Select All, then Save as Prompt.
        selectAll(in: input)
        let save = try XCTUnwrap(editMenuItem("Save as Prompt", timeout: 4), "Save as Prompt missing from the edit menu")
        capture("03-selection-edit-menu")
        save.tap()
        let first = app.buttons["assistant.saved-prompt.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        XCTAssertEqual(first.label, flattenedSample)
        XCTAssertEqual(input.value as? String, sample, "Saving must not change the draft")
        capture("04-saved-above-composer")

        // A second prompt.
        clear(input)
        input.typeText("Plan a high-protein dinner")
        selectAll(in: input)
        try XCTUnwrap(editMenuItem("Save as Prompt", timeout: 4)).tap()
        XCTAssertTrue(app.buttons["assistant.saved-prompt.1"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["assistant.saved-prompt.0"].label, "Plan a high-protein dinner")
        clear(input)
        dismissKeyboard()

        // Rename from the long-press menu.
        openMenu(on: app.buttons["assistant.saved-prompt.1"])
        capture("05-prompt-long-press-menu")
        app.buttons["Rename…"].tap()
        let alert = app.alerts["Rename Prompt"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        let renameField = alert.textFields.firstMatch
        renameField.tap()
        renameField.typeText("Avocado log")
        alert.buttons["Save"].tap()
        XCTAssertTrue(waitForLabel(app.buttons["assistant.saved-prompt.1"], "Avocado log"))

        // Icon from the long-press menu.
        openMenu(on: app.buttons["assistant.saved-prompt.1"])
        app.buttons["Icon"].tap()
        let avocado = app.buttons["🥑"]
        XCTAssertTrue(avocado.waitForExistence(timeout: 3))
        avocado.tap()

        // Reorder: move it to the front.
        openMenu(on: app.buttons["assistant.saved-prompt.1"])
        app.buttons["Move Earlier"].tap()
        XCTAssertTrue(waitForLabel(app.buttons["assistant.saved-prompt.0"], "Avocado log"))
        capture("06-renamed-icon-reordered")

        // Edit sheet: change the label.
        openMenu(on: app.buttons["assistant.saved-prompt.0"])
        app.buttons["Edit Prompt…"].tap()
        let title = app.textFields["assistant.saved-prompt.editor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        clear(title)
        title.typeText("Avocado + oat")
        capture("07-edit-prompt-sheet")
        app.buttons["assistant.saved-prompt.editor.save"].tap()
        XCTAssertTrue(waitForLabel(app.buttons["assistant.saved-prompt.0"], "Avocado + oat"))

        // Reuse: tap fills an editable draft and never sends.
        let sentBefore = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'UI test response'")).count
        app.buttons["assistant.saved-prompt.0"].tap()
        XCTAssertTrue(waitForValue(input, sample))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'UI test response'")).count, sentBefore)
        input.typeText(" today")
        XCTAssertEqual(input.value as? String, sample + " today")
        capture("08-prompt-filled-and-edited")
        app.buttons["assistant.send"].tap()
        XCTAssertTrue(app.staticTexts["UI test response with a durable source."].waitForExistence(timeout: 8))
        capture("09-sent-after-edit")

        // Persistence: identities, order, label and icon survive relaunch.
        app.terminate()
        app.launchArguments = ["-ofj-composer-demo", "interactive", "-ofj-keep-assistant-prompts"]
        app.launch()
        let restored = app.buttons["assistant.saved-prompt.0"]
        XCTAssertTrue(restored.waitForExistence(timeout: 10))
        XCTAssertEqual(restored.label, "Avocado + oat")
        XCTAssertEqual(app.buttons["assistant.saved-prompt.1"].label, "Plan a high-protein dinner")
        capture("10-restored-after-relaunch")
    }

    @MainActor
    func test2CustomInstructionsApplyAcrossRequestsAndRestore() throws {
        app.launch()
        openAssistantInstructions()
        capture("11-instructions-default")

        let toggle = app.switches["settings.assistant.custom-instructions.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        app.descendants(matching: .any)["settings.assistant.custom-instructions.disclosure"].firstMatch.tap()
        let editor = app.textViews["settings.assistant.custom-instructions.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.tap()
        editor.typeText("You are a terse coach. Answer in one sentence.")
        dismissKeyboard()
        capture("12-instructions-custom")

        tab("Assistant").tap()
        let input = app.textViews["assistant.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        send("First check", in: input)
        XCTAssertTrue(waitForCount("UI test response using custom instructions.", 1))
        send("Second check", in: input)
        XCTAssertTrue(waitForCount("UI test response using custom instructions.", 2))
        capture("13-custom-instructions-two-requests")

        openAssistantInstructions()
        let restore = app.buttons["settings.assistant.custom-instructions.restore"]
        XCTAssertTrue(scrollTo(restore))
        restore.tap()
        let confirmations = app.buttons.matching(NSPredicate(format: "label == %@", "Restore Default"))
        XCTAssertTrue(confirmations.element(boundBy: 1).waitForExistence(timeout: 3))
        confirmations.allElementsBoundByIndex.last?.tap()

        tab("Assistant").tap()
        send("Third check", in: input)
        XCTAssertTrue(waitForCount("UI test response with a durable source.", 1))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "UI test response using custom instructions.")).count, 2)
        capture("14-default-restored")
    }

    // MARK: Helpers

    /// iPhone exposes a bottom tab bar; iPadOS shows tabs as top buttons.
    private func tab(_ title: String) -> XCUIElement {
        let barButton = app.tabBars.buttons[title]
        if barButton.waitForExistence(timeout: 2) { return barButton }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func openAssistantInstructions() {
        tab("Journal").tap()
        if app.switches["settings.assistant.custom-instructions.toggle"].waitForExistence(timeout: 1) { return }
        let settings = app.buttons["journal.settings"]
        if settings.waitForExistence(timeout: 3) { settings.tap() }
        let ai = app.descendants(matching: .any)["settings.hub.ai"]
        if ai.waitForExistence(timeout: 2) {
            XCTAssertTrue(scrollTo(ai))
            ai.tap()
        }
        let assistant = app.descendants(matching: .any)["settings.hub.assistant"]
        if assistant.waitForExistence(timeout: 2) { assistant.tap() }
        let instructions = app.descendants(matching: .any)["settings.assistant.instructions"]
        XCTAssertTrue(scrollTo(instructions))
        instructions.tap()
    }

    private func send(_ text: String, in input: XCUIElement) {
        input.tap()
        input.typeText(text)
        app.buttons["assistant.send"].tap()
    }

    private func pasteOrType(_ text: String, into input: XCUIElement) {
        UIPasteboard.general.string = text
        for _ in 0..<3 {
            if let paste = editMenuItem("Paste", timeout: 1.5) {
                paste.tap()
                allowPasteIfAsked()
                if waitForValue(input, text, timeout: 3) { return }
            }
            input.tap()
        }
        input.typeText(text)
    }

    private func allowPasteIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 1) { allow.tap() }
    }

    private func selectAll(in input: XCUIElement) {
        for _ in 0..<4 {
            if let selectAll = editMenuItem("Select All", timeout: 1.5) {
                selectAll.tap()
                return
            }
            input.tap()
        }
        XCTFail("Select All did not appear in the edit menu")
    }

    /// A focused field that still holds the saved selection loses it to one
    /// delete; otherwise select everything first.
    private func clear(_ field: XCUIElement) {
        if (field.value(forKey: "hasKeyboardFocus") as? Bool) == true {
            field.typeText(XCUIKeyboardKey.delete.rawValue)
        } else {
            field.tap()
        }
        let value = field.value as? String ?? ""
        guard !value.isEmpty, value != field.placeholderValue else { return }
        selectAll(in: field)
        field.typeText(XCUIKeyboardKey.delete.rawValue)
    }

    private func editMenuItem(_ label: String, timeout: TimeInterval) -> XCUIElement? {
        let predicate = NSPredicate(format: "label == %@", label)
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for query in [app.menuItems, app.buttons, app.descendants(matching: .any)] {
                let element = query.matching(predicate).firstMatch
                if element.exists && element.isHittable { return element }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        } while Date() < deadline
        return nil
    }

    private func openMenu(on element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 3))
        element.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Move Earlier"].waitForExistence(timeout: 3), "Prompt menu did not open")
    }

    private func dismissKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 4) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 4) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForCount(_ label: String, _ count: Int, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if app.staticTexts.matching(NSPredicate(format: "label == %@", label)).count >= count { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
        return false
    }

    private func scrollTo(_ element: XCUIElement) -> Bool {
        if element.exists && element.isHittable { return true }
        for _ in 0..<8 {
            app.swipeUp()
            if element.exists && element.isHittable { return true }
        }
        return element.exists
    }

    /// Resting gap between the composer and a bottom tab bar (iPhone).
    private func recordRestingGap() {
        let composer = app.descendants(matching: .any)["assistant.composer"]
        let tabBar = app.tabBars.firstMatch
        guard composer.exists, tabBar.exists, tabBar.frame.minY > composer.frame.midY else { return }
        let gap = tabBar.frame.minY - composer.frame.maxY
        note("Resting composer-to-tab-bar gap: \(gap) pt")
        XCTAssertGreaterThan(gap, 0)
    }

    /// The composer should sit just above the software keyboard.
    private func recordKeyboardGap(_ input: XCUIElement) {
        let composer = app.descendants(matching: .any)["assistant.composer"]
        let keyboard = app.keyboards.firstMatch
        guard composer.exists, keyboard.waitForExistence(timeout: 2), keyboard.frame.height > 100 else { return }
        let gap = keyboard.frame.minY - composer.frame.maxY
        note("Composer-to-keyboard gap: \(gap) pt")
        XCTAssertGreaterThanOrEqual(gap, -1)
        // XCUI's keyboard frame starts below the predictive row (iPhone) or
        // shortcut bar (iPad), which the composer rests directly on.
        XCTAssertLessThan(gap, 72, "Excess space between the composer and the keyboard")
    }

    private func note(_ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = "ofjuat-note"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "ofjuat--\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
