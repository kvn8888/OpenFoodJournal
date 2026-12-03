import XCTest

extension ScreenshotTests {
    static let logFoodArtworkScreens: Set<String> = ["log-food-art-high", "log-food-art-high-edit", "log-food-art-legacy", "log-food-art-emoji", "settings-food-artwork"]

    @MainActor
    func captureArtworkLayouts(_ screens: Set<String>, in app: XCUIApplication, capture: (String) -> Void) {
        defer {
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_ART_RESOLUTION")
        }
        var walkthroughs = Self.logFoodArtworkScreens.intersection(screens)
        if walkthroughs.remove("log-food-art-high-edit") != nil { walkthroughs.insert("log-food-art-high") }
        for screen in walkthroughs.sorted() {
            let isSettings = screen == "settings-food-artwork"
            app.terminate()
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_ART_TAP")
            app.launchEnvironment["OFJ_FIXTURE_ART_RESOLUTION"] = isSettings ? "legacy" : String(screen.dropFirst("log-food-art-".count))
            app.launch()

            if isSettings {
                let settings = app.buttons["journal.settings"]
                XCTAssertTrue(settings.waitForExistence(timeout: 10))
                settings.tap()
                let appearance = app.descendants(matching: .any)["settings.hub.appearance"].firstMatch
                for _ in 0..<3 where !appearance.isHittable { app.swipeUp() }
                appearance.tap()
                let toggle = app.switches["settings.hub.artwork-resize"].firstMatch
                for _ in 0..<3 where !toggle.isHittable { app.swipeUp() }
                XCTAssertEqual(toggle.value as? String, "0")
                toggle.tap()
                XCTAssertEqual(toggle.value as? String, "1")
                capture(screen)
            }

            app.tapGalleryTab("Saved Foods")
            let food = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000001"]
            XCTAssertTrue(food.waitForExistence(timeout: 10))
            app.openGalleryLogFood(food)
            let resize = app.buttons["log-food.header"].firstMatch
            if isSettings {
                XCTAssertTrue(resize.waitForExistence(timeout: 10))
                XCTAssertEqual(resize.label, "Show larger food image")
                resize.tap()
                XCTAssertEqual(resize.label, "Show smaller food image")
                app.buttons["log-food.close"].tap()
                app.openGalleryLogFood(food)
                XCTAssertEqual(resize.label, "Show larger food image")
            } else {
                let layout = screen == "log-food-art-high" ? "expanded" : "compact"
                let identity = app.descendants(matching: .any)["log-food.artwork." + layout].firstMatch
                XCTAssertTrue(identity.waitForExistence(timeout: 10))
                XCTAssertTrue(identity.label.contains("Berry yogurt bowl"))
                XCTAssertFalse(resize.exists)
                identity.tap()
                XCTAssertTrue(identity.exists)
                if screens.contains(screen) { capture(screen) }
                if screens.contains("log-food-art-high-edit") && layout == "expanded" {
                    app.buttons["log-food.edit"].tap()
                    let name = app.descendants(matching: .any)["log-food.edit.name"].firstMatch
                    let kcal = app.staticTexts["kcal"].firstMatch
                    XCTAssertTrue(name.waitForExistence(timeout: 10))
                    let hint = app.buttons["ofj.toast.dismiss"].firstMatch
                    if hint.waitForExistence(timeout: 3) { hint.tap() }
                    XCTAssertGreaterThan(kcal.frame.minY - name.frame.maxY, 80)
                    XCTAssertFalse(app.buttons["log-food.quantity.increment"].exists)
                    capture("log-food-art-high-edit")
                    app.buttons["log-food.close"].tap()
                    XCTAssertTrue(identity.waitForExistence(timeout: 10))
                }
            }
        }
    }
}
