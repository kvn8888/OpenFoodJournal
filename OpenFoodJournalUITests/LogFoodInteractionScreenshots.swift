import Vision
import XCTest

/// Exercise the real Log Food sheet, including its edit transaction and the
/// toast window, against an independent in-memory fixture. This never sends a
/// request to Assistant or modifies the user's saved foods.
extension ScreenshotTests {
    static let artworkTravelScreens: Set<String> = ["log-food-expanded", "log-food-scrolled"]
    static let logFoodInteractionScreens: Set<String> = [
        "log-food-expanded", "log-food-scrolled", "log-food-edit", "log-food-toast",
        "log-food-micronutrients", "log-food-discard-menu", "log-food-delete-menu"
    ]

    @MainActor
    func captureLogFoodInteractions(
        _ screens: Set<String>,
        in app: XCUIApplication,
        capture: (String) -> Void
    ) {
        if screens == ["log-food-delete-menu"] {
            app.tapGalleryTab("Saved Foods")
            let food = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000001"]
            XCTAssertTrue(food.waitForExistence(timeout: 12))
            app.openGalleryLogFood(food)
            let edit = app.buttons["log-food.edit"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 10))
            edit.tap()
            let hint = app.buttons["ofj.toast.dismiss"].firstMatch
            if hint.waitForExistence(timeout: 3) && hint.isHittable { hint.tap() }
            let row = app.buttons["Delete Food"].firstMatch
            let submit = app.buttons["log-food.submit"].firstMatch
            let scroll = app.scrollViews["log-food.scroll"].firstMatch
            let upper = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.25))
            let lower = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.75))
            for _ in 0..<6 {
                if row.exists && row.isHittable && row.frame.maxY < submit.frame.minY { break }
                lower.press(forDuration: 0.10, thenDragTo: upper)
            }
            XCTAssertTrue(scroll.frame.contains(row.frame))
            XCTAssertLessThan(row.frame.maxY, submit.frame.minY)
            let source = row.frame
            row.tap()
            let delete = app.buttons["Delete"].firstMatch
            XCTAssertTrue(delete.waitForExistence(timeout: 8))
            XCTAssertTrue(app.frame.contains(delete.frame))
            XCTAssertLessThan(abs(delete.frame.midY - source.midY), 250)
            capture("log-food-delete-menu")
            return
        }
        app.terminate()
        app.launchEnvironment["OFJ_FIXTURE_ART_TAP"] = Self.artworkTravelScreens.isDisjoint(with: screens) ? nil : "1"
        app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_ACCENT_THEME")
        app.launchEnvironment["OFJ_FIXTURE_LOG_FOOD_PASS2"] = "1"
        app.launchEnvironment["OFJ_RECORD_MOTION"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 15))

        let food = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000001"]
        let header = app.buttons["log-food.header"].firstMatch
        let pencil = app.buttons["log-food.edit"].firstMatch
        let close = app.buttons["log-food.close"].firstMatch
        let submit = app.buttons["log-food.submit"].firstMatch
        let scroll = app.scrollViews["log-food.scroll"].firstMatch
        let collapsedTitle = app.descendants(matching: .any)["log-food.collapsed-title"].firstMatch
        let name = app.textFields["log-food.edit.name"].firstMatch
        let calories = app.textFields["log-food.edit.calories"].firstMatch
        let toast = app.descendants(matching: .any)["ofj.toast"].firstMatch

        func waitForTap(_ element: XCUIElement) {
            let ready = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true"),
                object: element
            )
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed,
                           "Missing tappable Log Food control: \(element.debugDescription)")
            XCTAssertTrue(element.isEnabled, "Disabled Log Food control: \(element.label)")
        }

        func waitForLabel(_ element: XCUIElement, containing label: String) {
            let match = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", label),
                object: element
            )
            XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 10), .completed,
                           "Expected \(label) in \(element.debugDescription)")
        }

        func settle() {
            // Capture the completed pinned-header / inline-edit motion, not
            // the intermediate layout. UI tests still wait on the real state.
            RunLoop.current.run(until: Date().addingTimeInterval(0.7))
        }

        app.tapGalleryTab("Saved Foods")
        waitForTap(food)
        app.openGalleryLogFood(food)
        waitForTap(close)
        XCTAssertTrue(app.descendants(matching: .any)["log-food.date"].firstMatch.waitForExistence(timeout: 5))
        let originalName = "Berry yogurt bowl"

        if screens.contains("log-food-micronutrients") {
            let disclosure = app.descendants(matching: .any)["log-food.micronutrients"].firstMatch
            let sodium = app.staticTexts["log-food.micro.sodium.value"]
            let fiber = app.staticTexts["log-food.micro.fiber.value"]
            disclosure.tap()
            waitForLabel(sodium, containing: "180 mg")
            waitForLabel(fiber, containing: "5 g")
            sodium.tap()
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            XCTAssertFalse(app.textFields["log-food.micro.sodium.value"].exists)
            capture("log-food-micronutrients")
            disclosure.tap()
            let increment = app.buttons["log-food.quantity.increment"].firstMatch
            waitForTap(increment)
            increment.tap()
            disclosure.tap()
            waitForLabel(sodium, containing: "360 mg")
            waitForLabel(fiber, containing: "10 g")
            disclosure.tap()
            let decrement = app.buttons["log-food.quantity.decrement"].firstMatch
            waitForTap(decrement)
            decrement.tap()
            pencil.tap()
            let editable = app.textFields["log-food.edit.micro.sodium.value"]
            XCTAssertTrue(editable.waitForExistence(timeout: 5))
            XCTAssertEqual(editable.value as? String, "180")
            close.tap()
        }

        if !Self.artworkTravelScreens.isDisjoint(with: screens) {
            waitForTap(header)
            header.tap()
            waitForLabel(header, containing: "Show smaller food image")
            settle()
            XCTAssertFalse(collapsedTitle.exists,
                           "At rest the expanded title should not also be in the toolbar")
            if screens.contains("log-food-expanded") { capture("log-food-expanded") }

            if screens.contains("log-food-scrolled") {
                // Scroll a controlled amount over the pinned art rather
                // than programmatically moving it.
                XCTAssertTrue(scroll.waitForExistence(timeout: 5))
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.75))
                let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.40))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
                settle()
                if !collapsedTitle.exists {
                    scroll.swipeUp(velocity: .slow)
                    settle()
                }
                XCTAssertTrue(collapsedTitle.waitForExistence(timeout: 8),
                              "Scrolling must reveal the collapsed food title in the native toolbar")
                XCTAssertEqual(collapsedTitle.label, originalName)
                capture("log-food-scrolled")

                for _ in 0..<4 where collapsedTitle.exists {
                    scroll.swipeDown(velocity: .fast)
                    settle()
                }
                XCTAssertFalse(collapsedTitle.exists,
                               "Returning to top should restore the large centered title")
                waitForTap(header)
                // Also exercise a short downward pull with real scroll physics.
                let pullStart = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.45))
                let pullEnd = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.61))
                pullStart.press(forDuration: 0.05, thenDragTo: pullEnd, withVelocity: .slow, thenHoldForDuration: 0.3)
                settle()
            }
            waitForTap(header)
            header.tap()
            waitForLabel(header, containing: "Show larger food image")
        }

        if screens.contains("log-food-edit") || screens.contains("log-food-toast") {
            // Two servings demonstrate that saving per-serving values
            // recalculates the existing log draft rather than resetting it.
            waitForLabel(submit, containing: "380 kcal")
            let increment = app.buttons["log-food.quantity.increment"].firstMatch
            waitForTap(increment)
            increment.tap()
            waitForLabel(submit, containing: "760 kcal")

            waitForTap(pencil)
            pencil.tap()
            XCTAssertTrue(app.navigationBars["Edit Food"].waitForExistence(timeout: 10))
            waitForLabel(submit, containing: "Save Changes")
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            XCTAssertEqual(name.value as? String, originalName)
            XCTAssertTrue(app.textFields["log-food.edit.brand"].exists)

            // A real passthrough overlay window must be visible ABOVE this
            // presented sheet. Do not tap Ask Assistant; it auto-sends.
            XCTAssertTrue(toast.waitForExistence(timeout: 10))
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(
                format: "label CONTAINS %@", "Let the Assistant fill these in"
            )).firstMatch.exists)
            let ask = app.buttons["ofj.toast.action"].firstMatch
            waitForTap(ask)
            XCTAssertEqual(ask.label, "Ask Assistant")
            let dismissHint = app.buttons["ofj.toast.dismiss"].firstMatch
            waitForTap(dismissHint)
            settle()
            XCTAssertLessThan(dismissHint.frame.maxY, submit.frame.minY,
                              "The toast must float above the Save Changes action")
            if screens.contains("log-food-toast") { capture("log-food-toast") }
            dismissHint.tap()
            XCTAssertTrue(toast.waitForNonExistence(timeout: 8))
            settle()
            if screens.contains("log-food-edit") {
                capture("log-food-edit")
                XCTAssertNoThrow(try assertEditRowTextIsVisible())
            }

            func replaceText(in field: XCUIElement, with text: String) {
                waitForTap(field)
                let prior = field.value as? String ?? ""
                // Tap inside the editable text area beyond the fixture text.
                // XCUI reports the field's padded bounds, including its outer margin.
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.5)).tap()
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: max(4, prior.count + 2)) + text)
                let done = app.buttons["Done"].firstMatch
                if done.exists && done.isHittable { done.tap() }
            }

            let savedName = "Berry yogurt bowl updated"
            replaceText(in: name, with: savedName)
            XCTAssertEqual(name.value as? String, savedName)
            // The shared numeric field selects its existing value on focus.
            waitForTap(calories)
            calories.tap()
            calories.typeText("400")
            XCTAssertEqual(Double(calories.value as? String ?? ""), 400)
            let keyboardDone = app.buttons["Done"].firstMatch
            if keyboardDone.exists && keyboardDone.isHittable { keyboardDone.tap() }
            waitForTap(submit)
            submit.tap()
            XCTAssertTrue(app.navigationBars["Log food"].waitForExistence(timeout: 10))
            waitForLabel(submit, containing: "800 kcal")
            XCTAssertTrue(name.waitForNonExistence(timeout: 5))
            let sodium = app.staticTexts["log-food.micro.sodium.value"]
            XCTAssertFalse(sodium.isHittable, "Saving must return to the collapsed micronutrient list.")
            let micros = app.descendants(matching: .any)["log-food.micronutrients"].firstMatch
            micros.tap()
            waitForTap(sodium)
            micros.tap()
            XCTAssertFalse(sodium.isHittable)

            // Reopen using the real Saved Foods context menu: the saved food
            // must retain its identity, updated values, and direct edit route.
            waitForTap(close)
            close.tap()
            waitForTap(food)
            food.press(forDuration: 1)
            let editFromList = app.buttons["Edit"].firstMatch
            waitForTap(editFromList)
            editFromList.tap()
            XCTAssertTrue(app.navigationBars["Edit Food"].waitForExistence(timeout: 10))
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            XCTAssertEqual(name.value as? String, savedName)
            XCTAssertEqual(Double(calories.value as? String ?? ""), 400)
            XCTAssertFalse(toast.exists, "The dismissed edit hint should not be shown again")

            replaceText(in: name, with: "Unsaved fixture name")
            XCTAssertEqual(name.value as? String, "Unsaved fixture name")
            waitForTap(close)
            close.tap()
            let discard = app.buttons["Discard Changes"].firstMatch
            waitForTap(discard)
            discard.tap()
            XCTAssertTrue(app.navigationBars["Log food"].waitForExistence(timeout: 10),
                          "Discard returns to logging, not the parent list")
            waitForTap(pencil)
            pencil.tap()
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            XCTAssertEqual(name.value as? String, savedName, "Discard must leave the saved name unchanged")
            XCTAssertEqual(Double(calories.value as? String ?? ""), 400)
            XCTAssertFalse(toast.exists)

            // A clean edit exits without prompting.
            waitForTap(close)
            close.tap()
            XCTAssertTrue(app.navigationBars["Log food"].waitForExistence(timeout: 10))
            XCTAssertFalse(discard.exists)

            // A disclosure the user opened survives both exit paths.
            micros.tap()
            waitForTap(sodium)
            for shouldSave in [true, false] {
                pencil.tap()
                replaceText(in: name, with: shouldSave ? savedName + " again" : "Discard me")
                if shouldSave {
                    submit.tap()
                } else {
                    close.tap()
                    waitForTap(discard)
                    discard.tap()
                }
                waitForTap(sodium)
            }
        }

        if screens.contains("log-food-discard-menu") || screens.contains("log-food-delete-menu") {
            waitForTap(pencil)
            pencil.tap()
            waitForTap(name)
            let addNutrient = app.buttons["log-food.edit.add-micronutrient"].firstMatch
            let vitaminA = app.textFields["log-food.edit.micro.vitamin_a.value"].firstMatch
            let upper = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.27))
            let lower = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.74))

            func reveal(_ target: XCUIElement, nearBottom: Bool) {
                for _ in 0..<7 {
                    if target.exists && target.isHittable && scroll.frame.contains(target.frame)
                        && target.frame.maxY <= submit.frame.minY { break }
                    let before = target.exists ? target.frame.midY : nil
                    let start = nearBottom ? lower : upper
                    let end = nearBottom ? upper : lower
                    start.press(forDuration: 0.10, thenDragTo: end)
                    if let before, target.exists {
                        if nearBottom { XCTAssertLessThan(target.frame.midY, before) }
                        else { XCTAssertGreaterThan(target.frame.midY, before) }
                    }
                }
                waitForTap(target)
                XCTAssertTrue(scroll.frame.contains(target.frame))
                XCTAssertLessThanOrEqual(target.frame.maxY, submit.frame.minY)
            }

            func addVitaminA() {
                let hint = app.buttons["ofj.toast.dismiss"].firstMatch
                if hint.exists && hint.isHittable {
                    hint.tap()
                    XCTAssertTrue(toast.waitForNonExistence(timeout: 5))
                }
                XCTAssertFalse(vitaminA.exists)
                reveal(addNutrient, nearBottom: true)
                addNutrient.tap()
                let option = app.buttons["Vitamin A"].firstMatch
                waitForTap(option)
                option.tap()
                XCTAssertTrue(vitaminA.waitForExistence(timeout: 5))
            }

            func cancelPopover(_ cancelTitle: String, outsideAt point: CGVector) {
                let cancel = app.buttons[cancelTitle].firstMatch
                if cancel.exists && cancel.isHittable {
                    cancel.tap()
                } else {
                    // On regular-width layouts, native popovers omit the cancel button.
                    scroll.coordinate(withNormalizedOffset: point).tap()
                }
            }

            if screens.contains("log-food-discard-menu") {
                addVitaminA()
                reveal(name, nearBottom: false)
                waitForTap(close)
                let source = close.frame
                close.tap()
                let discard = app.buttons["Discard Changes"].firstMatch
                waitForTap(discard)
                XCTAssertLessThan(abs(discard.frame.midY - source.midY), 170)
                settle()
                capture("log-food-discard-menu")
                cancelPopover("Keep Editing", outsideAt: CGVector(dx: 0.8, dy: 0.75))
                XCTAssertTrue(discard.waitForNonExistence(timeout: 5))
                XCTAssertTrue(vitaminA.exists, "Dismissing the confirmation must retain the unsaved nutrient")
                close.tap()
                waitForTap(discard)
                discard.tap()
                waitForTap(pencil)
                pencil.tap()
                waitForTap(name)
                XCTAssertFalse(vitaminA.exists, "Explicit Discard must restore the saved nutrients")
            }

            if screens.contains("log-food-delete-menu") {
                addVitaminA()
                let row = app.buttons["Delete Food"].firstMatch
                reveal(row, nearBottom: true)
                let source = row.frame
                row.tap()
                let delete = app.buttons["Delete"].firstMatch
                waitForTap(delete)
                XCTAssertTrue(app.frame.contains(delete.frame))
                XCTAssertLessThan(abs(delete.frame.midY - source.midY), 250)
                settle()
                capture("log-food-delete-menu")
                cancelPopover("Cancel", outsideAt: CGVector(dx: 0.15, dy: 0.1))
                XCTAssertTrue(delete.waitForNonExistence(timeout: 5))
                XCTAssertTrue(vitaminA.exists, "Cancelling Delete must keep the unsaved nutrient")
                reveal(row, nearBottom: true)
                row.tap()
                waitForTap(delete)
                delete.tap()
                XCTAssertTrue(close.waitForNonExistence(timeout: 8))
                XCTAssertFalse(food.exists, "Only confirming Delete should remove the saved fixture.")
            }
        }

        // Separate synthetic process for these routes; other captures get a
        // fresh in-memory store, and each opt-in launch resets the hint flag.
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_LOG_FOOD_PASS2")
        if ProcessInfo.processInfo.environment["OFJ_SCREENSHOT_RECORD_VIDEO"] != "1" {
            app.launchEnvironment.removeValue(forKey: "OFJ_RECORD_MOTION")
        }
    }

    /// Glass can obscure the rows even when their accessibility elements are hittable.
    @MainActor
    private func assertEditRowTextIsVisible() throws {
        let screenshot = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.009
        try VNImageRequestHandler(cgImage: screenshot).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        for label in ["Protein", "Sodium"] {
            XCTAssertTrue(text.contains { $0.localizedCaseInsensitiveContains(label) },
                          "The Edit Food screenshot should visibly contain \(label). Read: \(text)")
        }
    }
}
