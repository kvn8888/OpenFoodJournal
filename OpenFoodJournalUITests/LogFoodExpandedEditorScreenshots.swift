import XCTest

extension ScreenshotTests {
    @MainActor
    func captureExpandedEditor(in app: XCUIApplication, capture: (String) -> Void) {
        app.terminate()
        app.launchEnvironment["OFJ_FIXTURE_LOG_FOOD_PASS2"] = "1"
        app.launchEnvironment["OFJ_FIXTURE_ART_TAP"] = "1"
        app.launchEnvironment["OFJ_RECORD_MOTION"] = "1"
        app.launch()
        defer {
            app.terminate()
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_ART_TAP")
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_LOG_FOOD_PASS2")
            if ProcessInfo.processInfo.environment["OFJ_SCREENSHOT_RECORD_VIDEO"] != "1" {
                app.launchEnvironment.removeValue(forKey: "OFJ_RECORD_MOTION")
            }
        }

        app.tapGalleryTab("Saved Foods")
        let food = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000001"]
        XCTAssertTrue(food.waitForExistence(timeout: 10))
        app.openGalleryLogFood(food)

        let header = app.buttons["log-food.header"].firstMatch
        let pencil = app.buttons["log-food.edit"].firstMatch
        let close = app.buttons["log-food.close"].firstMatch
        let submit = app.buttons["log-food.submit"].firstMatch
        let name = app.descendants(matching: .any)["log-food.edit.name"].firstMatch
        let brand = app.textFields["log-food.edit.brand"].firstMatch
        let increment = app.buttons["log-food.quantity.increment"].firstMatch
        let kcal = app.staticTexts["kcal"].firstMatch
        let scroll = app.scrollViews["log-food.scroll"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertEqual(header.label, "Show larger food image")
        header.tap()
        XCTAssertEqual(header.label, "Show smaller food image")
        // The header's spring and the scroll view's deceleration can still be
        // moving when the accessibility label changes. Compare resting frames.
        func restingCalorieLabelY() -> CGFloat {
            var previous = kcal.frame.midY
            for _ in 0..<10 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
                let current = kcal.frame.midY
                if abs(current - previous) < 0.25 { return current }
                previous = current
            }
            XCTFail("The calorie label did not settle before measuring its position.")
            return previous
        }
        let initialKcalY = restingCalorieLabelY()
        let initialHeader = header.frame

        func scrollDownPage() {
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.57))
            let end = start.withOffset(CGVector(dx: 0, dy: -88))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }

        pencil.tap()
        XCTAssertTrue(brand.waitForExistence(timeout: 10))
        let dismissHint = app.buttons["ofj.toast.dismiss"].firstMatch
        XCTAssertTrue(dismissHint.waitForExistence(timeout: 10))
        dismissHint.tap()
        XCTAssertFalse(increment.exists)
        XCTAssertEqual(name.frame.midX, initialHeader.midX, accuracy: 4)
        XCTAssertLessThan(name.frame.midY, brand.frame.midY)
        XCTAssertGreaterThan(kcal.frame.minY - brand.frame.maxY, 80,
                             "The expanded artwork should still occupy the space above the nutrition card.")
        capture("log-food-expanded-editor")

        brand.tap()
        brand.typeText(" UAT")
        let done = app.buttons["Done"].firstMatch
        if done.exists && done.isHittable { done.tap() }
        let serving = app.textFields["log-food.edit.serving-size"].firstMatch
        for _ in 0..<4 where !serving.isHittable { scroll.swipeUp() }
        XCTAssertTrue(serving.isHittable, "Serving size and mappings must remain accessible when editing.")
        submit.tap()
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertEqual(header.label, "Show smaller food image")
        XCTAssertEqual(restingCalorieLabelY(), initialKcalY, accuracy: 5)
        XCTAssertTrue((header.value as? String)?.contains("UAT") == true)
        XCTAssertTrue(increment.isHittable)

        // Start partway down and leave the editor at a different offset.
        scrollDownPage()
        let scrolledY = restingCalorieLabelY()
        XCTAssertLessThan(scrolledY, initialKcalY - 25)
        pencil.tap()
        scroll.swipeDown()
        XCTAssertTrue(brand.isHittable)
        brand.tap()
        brand.typeText(" discard")
        if done.exists && done.isHittable { done.tap() }
        close.tap()
        let discard = app.buttons["Discard Changes"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(pencil.waitForExistence(timeout: 5))
        XCTAssertEqual(restingCalorieLabelY(), scrolledY, accuracy: 5, "Expanded Discard should return to the prior position; top was \(initialKcalY).")
        scroll.swipeDown()
        XCTAssertFalse((header.value as? String)?.contains("discard") == true)

        header.tap()
        XCTAssertEqual(header.label, "Show larger food image")
        pencil.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(name.frame.minX, initialHeader.minX + 40)
        close.tap()
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        XCTAssertEqual(header.label, "Show larger food image")

        // Expand the disclosure so even a large sheet can scroll in compact mode.
        app.descendants(matching: .any)["log-food.micronutrients"].firstMatch.tap()
        let compactTop = restingCalorieLabelY()
        scrollDownPage()
        let compactOffset = restingCalorieLabelY()
        XCTAssertLessThan(compactOffset, compactTop - 25)
        pencil.tap()
        scroll.swipeDown()
        brand.tap()
        brand.typeText(" compact")
        if done.exists && done.isHittable { done.tap() }
        submit.tap()
        XCTAssertTrue(pencil.waitForExistence(timeout: 5))
        XCTAssertEqual(restingCalorieLabelY(), compactOffset, accuracy: 5, "Compact Save should restore its scroll position.")
        scroll.swipeDown()
        XCTAssertEqual(header.label, "Show larger food image")
        XCTAssertTrue((header.value as? String)?.contains("compact") == true)
    }
}
