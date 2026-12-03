import XCTest

extension ScreenshotTests {
    static let editRowScreens: Set<String> = [
        "edit-micronutrients-rest", "edit-micronutrients-swipe", "edit-units-rest", "edit-units-swipe"
    ]

    @MainActor
    func captureEditRowDeletion(_ screens: Set<String>, in app: XCUIApplication, capture: (String) -> Void) {
        app.terminate()
        app.launchEnvironment["OFJ_FIXTURE_EDIT_ROW_DELETION"] = "1"
        app.launchEnvironment["OFJ_FIXTURE_LOG_FOOD_PASS2"] = "1"
        app.launchEnvironment["OFJ_RECORD_MOTION"] = "1"
        defer {
            app.terminate()
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_EDIT_ROW_DELETION")
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_LOG_FOOD_PASS2")
            if ProcessInfo.processInfo.environment["OFJ_SCREENSHOT_RECORD_VIDEO"] != "1" {
                app.launchEnvironment.removeValue(forKey: "OFJ_RECORD_MOTION")
            }
        }
        app.launch()
        app.tapGalleryTab("Saved Foods")
        let food = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000001"]
        XCTAssertTrue(food.waitForExistence(timeout: 10))
        app.openGalleryLogFood(food)

        let scroll = app.scrollViews["log-food.scroll"].firstMatch
        let pencil = app.buttons["log-food.edit"].firstMatch
        let submit = app.buttons["log-food.submit"].firstMatch
        let sodium = app.textFields["log-food.edit.micro.sodium.value"]
        let fiber = app.textFields["log-food.edit.micro.fiber.value"]
        let bowl = app.textFields["Equivalent amount for 1 bowl"]
        let scoop = app.textFields["Equivalent amount for 1 scoop"]
        let trash = app.buttons["Delete"].firstMatch

        func openEditor() {
            XCTAssertTrue(pencil.waitForExistence(timeout: 8))
            pencil.tap()
            XCTAssertTrue(app.navigationBars["Edit Food"].waitForExistence(timeout: 8))
        }

        func reveal(_ field: XCUIElement) {
            for _ in 0..<10 {
                if field.exists, field.isHittable,
                   field.frame.midY < submit.frame.minY - 20,
                   field.frame.midY > scroll.frame.minY + 25 { return }
                let up = !field.exists || field.frame.midY > scroll.frame.midY
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: up ? 0.63 : 0.36))
                let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: up ? 0.36 : 0.63))
                start.press(forDuration: 0.04, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            }
            XCTFail("Could not bring \(field) into view")
        }

        func enterDigit(_ digit: String, in field: XCUIElement) -> String {
            reveal(field)
            let previous = field.value as? String
            field.tap()
            field.typeText(digit)
            let edited = field.value as? String ?? ""
            XCTAssertNotEqual(edited, previous)
            XCTAssertTrue(edited.contains(digit))
            XCTAssertNotNil(Double(edited))
            let done = app.buttons["Done"].firstMatch
            if done.exists && done.isHittable { done.tap() }
            return edited
        }

        func remove(_ field: XCUIElement, full: Bool, route: String) {
            reveal(field)
            XCTAssertFalse(trash.isHittable)
            let cell = app.cells.containing(.textField, identifier: field.identifier.isEmpty ? field.label : field.identifier).firstMatch
            XCTAssertTrue(cell.exists, "A swipe starts on a native list row")
            let rest = "edit-\(route)-rest"
            if !full && screens.contains(rest) { capture(rest) }
            let start = cell.coordinate(withNormalizedOffset: CGVector(dx: full ? 0.95 : 0.72, dy: 0.5))
            let end = cell.coordinate(withNormalizedOffset: CGVector(dx: full ? 0.025 : 0.39, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: full ? .fast : .slow, thenHoldForDuration: 0.12)
            if !full {
                XCTAssertTrue(trash.waitForExistence(timeout: 5))
                let swiped = "edit-\(route)-swipe"
                if screens.contains(swiped) { capture(swiped) }
                trash.tap()
            }
            XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        }

        openEditor()
        let hintClose = app.buttons["ofj.toast.dismiss"].firstMatch
        if hintClose.waitForExistence(timeout: 5) { hintClose.tap() }

        // First exercise a short swipe and tap, then discard the transaction.
        // Repeat using full swipes and save, checking the same neighboring edits.
        var expectedFiber = "5"
        var expectedScoop = "50"
        for save in [false, true] {
            if save {
                expectedFiber = enterDigit("8", in: fiber)
                expectedScoop = enterDigit("6", in: scoop)
            }
            remove(sodium, full: save, route: "micronutrients")
            XCTAssertEqual(fiber.value as? String, expectedFiber)
            remove(bowl, full: save, route: "units")
            XCTAssertEqual(scoop.value as? String, expectedScoop)
            if save {
                submit.tap()
            } else {
                app.buttons["log-food.close"].firstMatch.tap()
                let discard = app.buttons["Discard Changes"].firstMatch
                XCTAssertTrue(discard.waitForExistence(timeout: 5))
                discard.tap()
            }
            XCTAssertTrue(pencil.waitForExistence(timeout: 8))
            openEditor()
            reveal(fiber)
            XCTAssertEqual(fiber.value as? String, expectedFiber)
            XCTAssertEqual(sodium.exists, !save)
            reveal(scoop)
            XCTAssertEqual(scoop.value as? String, expectedScoop)
            XCTAssertEqual(bowl.exists, !save)
        }
    }
}
