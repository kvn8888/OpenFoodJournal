import XCTest

/// Opt-in visual evidence from the real app, using only the Debug fixture store.
final class ScreenshotTests: XCTestCase {
    @MainActor
    func testCaptureSelectedScreens() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["OFJ_CAPTURE_SCREENSHOTS"] == "1" else {
            throw XCTSkip("Screenshot generation is an explicit CI action.")
        }
        continueAfterFailure = false
        let hubScreens: Set<String> = ["settings-bottom", "settings-search", "settings-goals", "settings-appearance", "settings-ai", "settings-data-sync", "settings-gradient", "settings-pantry", "settings-onboarding-gradient", "settings-onboarding-weight-loss", "settings-food-icons"]
        let whatsNewScreens: Set<String> = ["whats-new", "whats-new-previous"]
        let galleryScreens = Set(["journal", "scan", "food-bank", "history", "assistant", "settings", "log-food"])
            .union(hubScreens).union(whatsNewScreens)
        let iconScreens: Set<String> = ["food-icon-default", "food-icon-editor"]
        let containerForms: Set<String> = ["container-list", "container-list-accent", "container-start", "container-weigh"]
        let supported = galleryScreens.union(iconScreens).union(Self.logFoodArtworkScreens).union(containerForms).union(Self.journalInteractionScreens).union(Self.logFoodInteractionScreens).union(Self.editRowScreens).union(["assistant-camera-sample", "assistant-live", "assistant-memory", "log-food-expanded-editor", "scan-add-angle", "container-picker", "assistant-column", "assistant-serving-error",
                                            "assistant-temporary-inline", "assistant-temporary-inline-reply", "settings-about", "shelf-expiry", "shelf-expiry-archive"])
        let selection = environment["OFJ_SCREENSHOT_SCREENS"] ?? "all"
        let screens = selection == "all" ? galleryScreens : Set(selection.split(separator: ",").map(String.init))
        let appearance = environment["OFJ_SCREENSHOT_APPEARANCE"] ?? "light"
        XCTAssertFalse(screens.isEmpty)
        XCTAssertTrue(screens.isSubset(of: supported), "Unknown screenshot selection: \(selection)")
        XCTAssertTrue(["light", "dark"].contains(appearance))

        let app = XCUIApplication()
        if screens.contains("log-food") {
            app.launchEnvironment["OFJ_FIXTURE_ART_TAP"] = "1"
        }
        if screens.contains("settings-onboarding-gradient") || screens.contains("settings-onboarding-weight-loss") || screens.contains("settings-food-icons") {
            app.launchEnvironment["OFJ_FIXTURE_ONBOARDING_OPTIONS"] = "1"
        }
        let cameraSample = screens.contains("assistant-camera-sample")
        if cameraSample || screens.contains("assistant-live") { app.launchEnvironment["OFJ_LIVE_FIXTURE"] = "1" }
        if screens.contains("assistant-memory") { app.launchEnvironment["OFJ_MEMORY_FIXTURE"] = "1" }
        app.launchEnvironment["OFJ_UI_TEST_MODE"] = "1"
        app.launchEnvironment["OFJ_SCREENSHOT_MODE"] = "1"
        if environment["OFJ_SCREENSHOT_RECORD_VIDEO"] == "1" {
            app.launchEnvironment["OFJ_RECORD_MOTION"] = "1"
        }
        app.launchEnvironment["TZ"] = "UTC"
        if screens.contains("container-picker") || !screens.isDisjoint(with: containerForms) {
            app.launchEnvironment["OFJ_FIXTURE_CONTAINER_PICKER"] = "1"
        }
        if !screens.isDisjoint(with: containerForms) {
            app.launchEnvironment["OFJ_FIXTURE_CONTAINER_LIST"] = "1"
        }
        if screens.contains("assistant-serving-error") {
            app.launchEnvironment["OFJ_FIXTURE_SERVING_ERROR"] = "1"
        }
        let shelfExpiryCapture = screens.contains("shelf-expiry") || screens.contains("shelf-expiry-archive")
        if shelfExpiryCapture {
            app.launchEnvironment["OFJ_FIXTURE_SHELF_EXPIRY"] = "1"
        }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 15))

        func capture(_ screen: String) {
            // Include system chrome as displayed, even when a sheet or a
            // navigation destination owns a different app window.
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "ofj--\(screen)--\(appearance)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }

        func tab(_ title: String) {
            app.tapGalleryTab(title)
        }

        if screens.contains("journal") {
            XCTAssertTrue(app.navigationBars["August 2026"].waitForExistence(timeout: 10))
            capture("journal")
        }
        if screens.contains("scan") {
            let add = app.descendants(matching: .any)["journal.add"]
            XCTAssertTrue(add.waitForExistence(timeout: 10))
            // The radial menu recognizes a short press. A synthesized tap may be too brief.
            add.press(forDuration: 0.1)
            let scan = app.descendants(matching: .any)["journal.action.scan"]
            XCTAssertTrue(scan.waitForExistence(timeout: 10), "The Journal add menu did not open")
            scan.tap()
            let preview = app.descendants(matching: .any)["scan.screenshot-preview"]
            XCTAssertTrue(preview.waitForExistence(timeout: 10), "Expected camera-free screenshot mode")
            for label in ["Scan Food", "Barcode", "Food Label", "Exit camera", "Capture photo",
                          "Choose from photo library", "Turn torch on",
                          "Set camera zoom to 0.5 times", "Set camera zoom to 1 time", "Set camera zoom to 2 times"] {
                XCTAssertTrue(app.buttons[label].exists, "Missing camera control: \(label)")
                XCTAssertTrue(app.buttons[label].isEnabled, "Unavailable preview control: \(label)")
            }
            // These actions only update local presentation state in this mode.
            app.buttons["Barcode"].tap()
            XCTAssertTrue(app.buttons["Barcode"].isSelected)
            app.buttons["Food Label"].tap()
            XCTAssertTrue(app.buttons["Food Label"].isSelected)
            app.buttons["Scan Food"].tap()
            app.buttons["Set camera zoom to 2 times"].tap()
            XCTAssertTrue(app.buttons["Set camera zoom to 2 times"].isSelected)
            app.buttons["Set camera zoom to 0.5 times"].tap()
            XCTAssertTrue(app.buttons["Set camera zoom to 0.5 times"].isSelected)
            app.buttons["Set camera zoom to 1 time"].tap()
            app.buttons["Turn torch on"].tap()
            XCTAssertTrue(app.buttons["Turn torch off"].waitForExistence(timeout: 5))
            app.buttons["Turn torch off"].tap()
            app.buttons["Capture photo"].tap()
            app.buttons["Choose from photo library"].tap()
            XCTAssertTrue(app.buttons["Exit camera"].isHittable, "Preview must not open hardware or permission UI")
            capture("scan")
            app.buttons["Exit camera"].tap()
            XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 10))
        }
        func openContainers() -> XCUIElement {
            let add = app.descendants(matching: .any)["journal.add"]
            XCTAssertTrue(add.waitForExistence(timeout: 10))
            add.press(forDuration: 0.1)
            let containers = app.descendants(matching: .any)["journal.action.containers"]
            XCTAssertTrue(containers.waitForExistence(timeout: 10))
            containers.tap()
            let start = app.buttons["container.start"]
            XCTAssertTrue(start.waitForExistence(timeout: 10))
            XCTAssertTrue(start.isHittable)
            XCTAssertTrue(app.navigationBars["Containers"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.navigationBars["Containers"].buttons["Start Tracking"].exists,
                           "Start Tracking belongs in the bottom bar, not the toolbar.")
            return start
        }

        if !screens.isDisjoint(with: ["container-picker", "container-list", "container-weigh", "container-start"]) {
            let start = openContainers()
            if screens.contains("container-list") || screens.contains("container-weigh") {
                let weigh = app.buttons["container.weigh.00000000-0000-4000-8000-000000003000"]
                let completed = app.buttons["container.completed.00000000-0000-4000-8000-000000003001"]
                XCTAssertTrue(weigh.waitForExistence(timeout: 10))
                XCTAssertTrue(completed.waitForExistence(timeout: 10))
                if screens.contains("container-list") { capture("container-list") }
                weigh.tap()
                XCTAssertTrue(app.navigationBars["Complete Container"].waitForExistence(timeout: 10))
                if screens.contains("container-weigh") {
                    let weight = app.textFields.firstMatch
                    XCTAssertTrue(weight.waitForExistence(timeout: 10))
                    XCTAssertTrue(weight.isHittable)
                    weight.tap()
                    weight.typeText("400")
                    XCTAssertEqual(weight.value as? String, "400")
                    let done = app.buttons["Done"].firstMatch
                    if done.exists && done.isHittable { done.tap() }
                    let calculate = app.buttons["Calculate"]
                    XCTAssertTrue(calculate.isEnabled)
                    capture("container-weigh")
                    calculate.tap()
                    XCTAssertTrue(app.staticTexts["100g"].waitForExistence(timeout: 10),
                                  "The 500 g fixture should now show 100 g consumed.")
                }
                app.buttons["Cancel"].tap()
                XCTAssertTrue(start.waitForExistence(timeout: 10))
                completed.tap()
                XCTAssertTrue(app.navigationBars["Start Tracking"].waitForExistence(timeout: 10))
                app.buttons["container.tracking.close"].tap()
                XCTAssertTrue(start.waitForExistence(timeout: 10))
            }
            start.tap()
            XCTAssertTrue(app.navigationBars["Pick a Food"].waitForExistence(timeout: 10))
            let recent = app.buttons["container.picker.recent.00000000-0000-4000-8000-000000000006"]
            let firstAll = app.buttons["container.picker.all.00000000-0000-4000-8000-000000000001"]
            XCTAssertTrue(recent.waitForExistence(timeout: 10))
            XCTAssertTrue(firstAll.waitForExistence(timeout: 10))
            if screens.contains("container-picker") { capture("container-picker") }
            if screens.contains("container-start") {
                recent.tap()
                XCTAssertTrue(app.navigationBars["Start Tracking"].waitForExistence(timeout: 10))
                XCTAssertFalse(app.buttons["Change"].exists)
                XCTAssertTrue(app.descendants(matching: .any)["container.tracking.serving-weight"].waitForExistence(timeout: 10))
                let close = app.buttons["container.tracking.close"]
                XCTAssertTrue(close.waitForExistence(timeout: 10))
                capture("container-start")
                close.tap()
                XCTAssertTrue(app.navigationBars["Pick a Food"].waitForExistence(timeout: 10))
                XCTAssertTrue(recent.waitForExistence(timeout: 10), "Closing Start Tracking must return to the same picker.")
                recent.tap()
                XCTAssertTrue(app.navigationBars["Start Tracking"].waitForExistence(timeout: 10))
                let submit = app.buttons["container.tracking.submit"]
                XCTAssertTrue(submit.waitForExistence(timeout: 10))
                XCTAssertTrue(submit.isEnabled, "Known serving and last end weight should prefill the synthetic form.")
                submit.tap()
                XCTAssertTrue(app.navigationBars["Containers"].waitForExistence(timeout: 10),
                              "Completing the form must dismiss both sheets.")
            }
            // Avoid relying on a drag gesture to close two nested sheets.
            // Each screenshot-mode launch has a fresh isolated in-memory store.
            app.terminate()
            app.launch()
            XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 15))
        }
        if screens.contains("container-list-accent") {
            app.terminate()
            app.launchEnvironment["OFJ_FIXTURE_ACCENT_THEME"] = "harvestOrange"
            app.launch()
            XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 15))
            _ = openContainers()
            capture("container-list-accent")
            app.terminate()
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_ACCENT_THEME")
            app.launch()
            XCTAssertTrue(app.buttons["journal.settings"].waitForExistence(timeout: 15))
        }
        if screens.contains("food-bank") || screens.contains("log-food") || shelfExpiryCapture {
            tab("Saved Foods")
            let food = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000001"]
            XCTAssertTrue(food.waitForExistence(timeout: 10), "Saved Foods fixtures were not seeded")
            if screens.contains("food-bank") { capture("food-bank") }
            if shelfExpiryCapture {
                let recent = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000002"]
                XCTAssertTrue(recent.waitForExistence(timeout: 10))
                XCTAssertFalse(food.label.lowercased().contains("on shelf"),
                               "The eight-day-old pin must lose its suffix without removing the saved food.")
                XCTAssertTrue(recent.label.lowercased().contains("on shelf"),
                              "An unexpired pin must remain visibly on Shelf.")
                // The eight-day-old food remains active; the fifteen-day-old
                // food follows the independent cosmetic archive instead.
                let old = app.buttons["food-bank.food.00000000-0000-4000-8000-000000000006"]
                XCTAssertFalse(old.exists, "Fifteen-day-old food must not browse as active.")
                if screens.contains("shelf-expiry") { capture("shelf-expiry") }
                let addMenu = app.buttons["saved-foods.menu.add"]
                XCTAssertTrue(addMenu.waitForExistence(timeout: 10))
                addMenu.tap()
                let archive = app.buttons["Archive"]
                XCTAssertTrue(archive.waitForExistence(timeout: 10))
                archive.tap()
                XCTAssertTrue(app.navigationBars["Archive"].waitForExistence(timeout: 10))
                XCTAssertTrue(app.staticTexts["1 archived food"].waitForExistence(timeout: 10))
                let archivedFood = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Blueberries")).firstMatch
                XCTAssertTrue(archivedFood.waitForExistence(timeout: 10), "An expired old food must still be saved in Archive.")
                XCTAssertFalse(archivedFood.label.lowercased().contains("on shelf"))
                XCTAssertTrue(archivedFood.label.lowercased().contains("auto archived"))
                if screens.contains("shelf-expiry-archive") { capture("shelf-expiry-archive") }
                app.buttons["Done"].tap()
                XCTAssertTrue(food.waitForExistence(timeout: 10))
            }
            if screens.contains("log-food") {
                app.openGalleryLogFood(food)
                let header = app.buttons["log-food.header"].firstMatch
                XCTAssertTrue(header.waitForExistence(timeout: 5))
                XCTAssertEqual(header.label, "Show smaller food image")
                capture("log-food")
                header.tap()
                let expand = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "exists == true AND label == %@", "Show larger food image"),
                    object: header
                )
                XCTAssertEqual(XCTWaiter.wait(for: [expand], timeout: 5), .completed)
                if environment["OFJ_SCREENSHOT_RECORD_VIDEO"] == "1" {
                    app.buttons["log-food.quantity.increment"].tap()
                    app.buttons["log-food.quantity.decrement"].tap()
                    let units = app.buttons["log-food.unit-menu"]
                    XCTAssertTrue(units.isHittable)
                    units.tap()
                    app.buttons["g"].firstMatch.tap()
                    XCTAssertEqual(units.value as? String, "g")
                    units.tap()
                    app.buttons["Add Unit"].firstMatch.tap()
                    XCTAssertTrue(app.textFields["Equivalent amount"].waitForExistence(timeout: 3))
                    app.buttons["Cancel"].firstMatch.tap()
                    XCTAssertTrue(units.isHittable)
                }
                app.closeLogFood()
                XCTAssertTrue(food.waitForExistence(timeout: 10))
            }
        }
        if screens.contains("history") {
            tab("History")
            XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
            capture("history")
        }
        if screens.contains("assistant-memory") {
            tab("Assistant")
            // Wide iPad windows show the chat list without a button.
            let history = app.buttons["assistant.sidebar.open"].firstMatch
            if history.waitForExistence(timeout: 5) { history.tap() }
            let memory = app.buttons["assistant.memory"].firstMatch
            XCTAssertTrue(memory.waitForExistence(timeout: 10))
            memory.tap()
            let add = app.buttons["memory.add"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8))
            add.tap()
            let topic = app.descendants(matching: .any)["memory.topic"].firstMatch
            XCTAssertTrue(topic.waitForExistence(timeout: 8))
            topic.tap()
            topic.typeText("Recipe style")
            let preference = app.descendants(matching: .any)["memory.preference"].firstMatch
            preference.tap()
            preference.typeText("Put substitutions first")
            app.buttons["Save"].firstMatch.tap()
            let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Recipe style")).firstMatch
            XCTAssertTrue(saved.waitForExistence(timeout: 8))
            capture("assistant-memory")
            app.buttons["Done"].firstMatch.tap()
            memory.tap()
            XCTAssertTrue(saved.waitForExistence(timeout: 8))
            saved.swipeLeft()
            app.buttons["Forget"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Nothing Remembered Yet"].waitForExistence(timeout: 5))
            app.buttons["Done"].firstMatch.tap()
        }
        if cameraSample || screens.contains("assistant-live") {
            tab("Assistant")
            let add = app.buttons["assistant.attach"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8))
            add.tap()
            let live = app.buttons["assistant.attach.live"].firstMatch
            XCTAssertTrue(live.waitForExistence(timeout: 8))
            live.tap()
            let start = app.buttons["Start voice"].firstMatch
            XCTAssertTrue(start.waitForExistence(timeout: 8))
            if screens.contains("assistant-live") { capture("assistant-live") }
            if cameraSample {
                start.tap()
                let share = app.buttons["Share camera"].firstMatch
                XCTAssertTrue(share.waitForExistence(timeout: 8))
                share.tap()
                let photo = app.buttons["Add photo"].firstMatch
                XCTAssertTrue(photo.waitForExistence(timeout: 8))
                photo.tap()
                XCTAssertTrue(app.buttons["Review 1 photo"].waitForExistence(timeout: 8))
                XCTAssertTrue(app.buttons["assistant.live.review"].waitForExistence(timeout: 5))
                capture("assistant-camera-sample")
                app.buttons["assistant.live.review"].firstMatch.tap()
                let send = app.buttons["Send"].firstMatch
                XCTAssertTrue(send.waitForExistence(timeout: 5))
                XCTAssertTrue(send.isEnabled)
                send.tap()
                XCTAssertTrue(app.buttons["Review 1 photo"].waitForNonExistence(timeout: 5))
                app.buttons["Mute"].firstMatch.tap()
                XCTAssertTrue(app.buttons["Unmute"].waitForExistence(timeout: 5))
                app.buttons["Stop video"].firstMatch.tap()
                XCTAssertTrue(share.waitForExistence(timeout: 5))
                app.buttons["End"].firstMatch.tap()
                XCTAssertTrue(share.waitForNonExistence(timeout: 5))
            } else { app.buttons["Close"].firstMatch.tap() }
        }
        if screens.contains("assistant") || screens.contains("assistant-column") {
            tab("Assistant")
            XCTAssertTrue(app.navigationBars["Today's nutrition"].waitForExistence(timeout: 10))
            if screens.contains("assistant") { capture("assistant") }
            if screens.contains("assistant-column") {
                let newChat = app.buttons["assistant.column.new"]
                if !newChat.exists {
                    let history = app.buttons["assistant.sidebar.open"]
                    XCTAssertTrue(history.isHittable)
                    history.tap()
                }
                XCTAssertTrue(newChat.waitForExistence(timeout: 5), "Expected iPad-style chat history. Window: \(app.frame)")
                XCTAssertTrue(newChat.isHittable)
                let search = app.textFields["Search chats"]
                XCTAssertTrue(search.isHittable)
                capture("assistant-column")
                XCTAssertFalse(app.buttons["assistant.sidebar.open"].exists)
                search.tap()
                search.typeText("Today")
                XCTAssertEqual(search.value as? String, "Today")
                XCTAssertTrue(newChat.isHittable, "Typing must leave the thread column on screen")
                search.typeText("\n")
            }
        }
        // Temporary Chat's opt-in gallery PNGs are captured in the same UI test
        // that sends the sample photo and checks the normal history afterward.
        if screens.contains("assistant-serving-error") {
            tab("Assistant")
            let input = app.textViews["assistant.input"]
            XCTAssertTrue(input.waitForExistence(timeout: 10))
            input.tap()
            input.typeText("Review this serving mapping")
            app.buttons["assistant.send"].tap()
            let errorReply = app.staticTexts["The serving weight is inconsistent: 100 g cannot equal 50 g. Nothing was saved."]
            XCTAssertTrue(errorReply.waitForExistence(timeout: 15), "Validation must fail before requesting approval")
            XCTAssertFalse(app.buttons["Allow"].exists)
            let activity = app.buttons["assistant.tool-activity"].firstMatch
            XCTAssertTrue(activity.waitForExistence(timeout: 10))
            activity.tap()
            XCTAssertTrue(app.staticTexts["Failed · save food"].waitForExistence(timeout: 5))
            capture("assistant-serving-error")
        }
        if screens.contains("settings") || screens.contains("settings-about") || !screens.isDisjoint(with: hubScreens.union(whatsNewScreens).union(iconScreens)) {
            // iPad has no tab bar; the Journal is already showing after launch.
            let settingsButton = app.buttons["journal.settings"]
            if !(settingsButton.exists && settingsButton.isHittable) { tab("Journal") }
            settingsButton.tap()
            let hubSearch = app.descendants(matching: .any)["settings.hub.search"]
            func settingsVisible() -> Bool {
                app.navigationBars["Settings"].waitForExistence(timeout: 10) || hubSearch.waitForExistence(timeout: 5)
            }
            XCTAssertTrue(settingsVisible(), "Settings did not open")
            if screens.contains("settings") { capture("settings") }

            // Modular Hub pages (Debug and Preview builds).
            func openHub(_ identifier: String, title: String, screen: String, verify: () -> Void = {}) {
                let row = app.descendants(matching: .any)[identifier]
                for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp() }
                XCTAssertTrue(row.waitForExistence(timeout: 10), "Missing \(identifier)")
                row.tap()
                XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10))
                capture(screen)
                verify()
                app.navigationBars[title].buttons.element(boundBy: 0).tap()
                XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
            }
            if !screens.isDisjoint(with: iconScreens) {
                func tapRow(_ id: String) {
                    let row = app.descendants(matching: .any)[id].firstMatch
                    for _ in 0..<6 where !row.isHittable { app.swipeUp() }
                    XCTAssertTrue(row.isHittable, id)
                    row.tap()
                }
                tapRow("settings.hub.ai")
                tapRow("settings.hub.assistant")
                tapRow("settings.assistant.instructions")
                if screens.contains("food-icon-default") {
                    tapRow("settings.food-icon.default-style.toggle")
                    XCTAssertTrue(app.staticTexts["settings.food-icon.default-style"].exists)
                    // Capture the fully expanded native disclosure.
                    RunLoop.current.run(until: Date().addingTimeInterval(0.65))
                    capture("food-icon-default")
                    tapRow("settings.food-icon.default-style.toggle")
                }
                if screens.contains("food-icon-editor") {
                    let toggle = app.switches["settings.assistant.custom-instructions.toggle"]
                    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                    tapRow("settings.food-icon.style.disclosure")
                    tapRow("settings.food-icon.style.start-default")
                    let editor = app.textViews["settings.food-icon.style.editor"]
                    XCTAssertTrue((editor.value as? String)?.contains("3D emoji") == true)
                    capture("food-icon-editor")
                }
                for _ in 0..<3 { app.navigationBars.buttons.element(boundBy: 0).tap() }
                XCTAssertTrue(settingsVisible())
            }
            if screens.contains("settings-ai") {
                openHub("settings.hub.ai", title: "AI & Models", screen: "settings-ai")
            }
            if screens.contains("settings-goals") {
                openHub("settings.hub.goals", title: "Goals & Meals", screen: "settings-goals") {
                    let calories = app.textFields.firstMatch
                    XCTAssertTrue(calories.isHittable)
                    let original = (calories.value as? String ?? "").filter(\.isNumber)
                    XCTAssertFalse(original.isEmpty)
                    calories.tap()
                    calories.typeText("1850")
                    XCTAssertEqual((calories.value as? String)?.filter(\.isNumber), "1850")
                    calories.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + original)
                    XCTAssertEqual((calories.value as? String)?.filter(\.isNumber), original)
                }
            }
            if screens.contains("settings-appearance") {
                openHub("settings.hub.appearance", title: "Appearance", screen: "settings-appearance")
            }
            if screens.contains("settings-data-sync") {
                let row = app.descendants(matching: .any)["settings.hub.data"]
                for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
                XCTAssertTrue(row.waitForExistence(timeout: 10))
                row.tap()
                XCTAssertTrue(app.navigationBars["Data & Backup"].waitForExistence(timeout: 10))
                let account = app.descendants(matching: .any)["settings.hub.icloud.account"].firstMatch
                XCTAssertTrue(account.waitForExistence(timeout: 10))
                let localOnly = "Local only"
                XCTAssertTrue(account.label.contains(localOnly)
                              || (account.value as? String)?.contains(localOnly) == true
                              || app.staticTexts[localOnly].exists)
                let explanation = app.staticTexts["This session keeps changes in memory until the app quits."]
                XCTAssertFalse(explanation.exists)
                capture("settings-data-sync")

                account.tap()
                XCTAssertTrue(explanation.waitForExistence(timeout: 5))
                XCTAssertFalse(app.descendants(matching: .any)["settings.hub.icloud.transfer"].exists)
                XCTAssertFalse(app.buttons["settings.hub.icloud.refresh"].exists)
                app.navigationBars["Data & Backup"].buttons.element(boundBy: 0).tap()
                XCTAssertTrue(settingsVisible())
                for _ in 0..<6 { app.swipeDown() }
            }
            if screens.contains("settings-gradient") || screens.contains("settings-pantry") {
                let appearanceRow = app.descendants(matching: .any)["settings.hub.appearance"]
                for _ in 0..<6 where !(appearanceRow.exists && appearanceRow.isHittable) { app.swipeUp() }
                XCTAssertTrue(appearanceRow.waitForExistence(timeout: 10))
                appearanceRow.tap()
                XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 10))
                if screens.contains("settings-gradient") {
                    let gradient = app.descendants(matching: .any)["settings.hub.journal-background"]
                    for _ in 0..<4 where !(gradient.exists && gradient.isHittable) { app.swipeUp() }
                    XCTAssertTrue(gradient.waitForExistence(timeout: 10))
                    gradient.tap()
                    XCTAssertTrue(app.navigationBars["Background gradient"].waitForExistence(timeout: 10))
                    let mint = app.buttons["settings.gradient.mint"]
                    XCTAssertTrue(mint.waitForExistence(timeout: 10))
                    mint.tap()
                    XCTAssertTrue(mint.isSelected)
                    capture("settings-gradient")
                    let original = app.buttons["settings.gradient.appDefault"]
                    XCTAssertTrue(original.exists)
                    original.tap()
                    XCTAssertTrue(original.isSelected)
                    app.navigationBars["Background gradient"].buttons.element(boundBy: 0).tap()
                    XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 10))
                }
                if screens.contains("settings-pantry") {
                    let preference = app.switches["settings.hub.use-pantry"]
                    for _ in 0..<4 where !(preference.exists && preference.isHittable) { app.swipeUp() }
                    XCTAssertTrue(preference.waitForExistence(timeout: 10))
                    XCTAssertEqual(preference.value as? String, "0")
                    preference.tap()
                    XCTAssertEqual(preference.value as? String, "1")
                    capture("settings-pantry")
                    app.navigationBars["Appearance"].buttons.element(boundBy: 0).tap()
                    XCTAssertTrue(settingsVisible())
                    let collection = app.descendants(matching: .any)["settings.hub.food-bank"]
                    for _ in 0..<4 where !(collection.exists && collection.isHittable) { app.swipeUp() }
                    XCTAssertTrue(collection.waitForExistence(timeout: 10))
                    collection.tap()
                    XCTAssertTrue(app.navigationBars["Pantry"].waitForExistence(timeout: 10))
                    app.navigationBars["Pantry"].buttons.element(boundBy: 0).tap()
                    XCTAssertTrue(settingsVisible())
                    for _ in 0..<6 { app.swipeDown() }
                    for _ in 0..<6 where !(appearanceRow.exists && appearanceRow.isHittable) { app.swipeUp() }
                    appearanceRow.tap()
                    XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 10))
                    for _ in 0..<4 where !(preference.exists && preference.isHittable) { app.swipeUp() }
                    XCTAssertEqual(preference.value as? String, "1")
                    preference.tap()
                    XCTAssertEqual(preference.value as? String, "0")
                }
                app.navigationBars["Appearance"].buttons.element(boundBy: 0).tap()
                XCTAssertTrue(settingsVisible())
                for _ in 0..<6 { app.swipeDown() }
            }
            if screens.contains("settings-food-icons") {
                let collection = app.descendants(matching: .any)["settings.hub.food-bank"]
                for _ in 0..<6 where !(collection.exists && collection.isHittable) { app.swipeUp() }
                XCTAssertTrue(collection.waitForExistence(timeout: 10))
                collection.tap()
                XCTAssertTrue(app.navigationBars["Saved Foods"].waitForExistence(timeout: 10))
                app.descendants(matching: .any)["settings.hub.food-icons"].tap()
                XCTAssertTrue(app.navigationBars["Food Icons"].waitForExistence(timeout: 10))
                XCTAssertEqual(app.switches["settings.food-icons.generate"].value as? String, "1")
                XCTAssertEqual(app.switches["settings.food-icons.images"].value as? String, "1")
                XCTAssertTrue(app.staticTexts["OpenAI images"].exists || app.descendants(matching: .any)["settings.hub.key.openAI"].exists)
                capture("settings-food-icons")
                app.navigationBars["Food Icons"].buttons.element(boundBy: 0).tap()
                app.navigationBars["Saved Foods"].buttons.element(boundBy: 0).tap()
                for _ in 0..<6 { app.swipeDown() }
            }
            if screens.contains("settings-onboarding-gradient") || screens.contains("settings-onboarding-weight-loss") {
                let about = app.descendants(matching: .any)["settings.hub.about"]
                for _ in 0..<6 where !(about.exists && about.isHittable) { app.swipeUp() }
                XCTAssertTrue(about.waitForExistence(timeout: 10))
                about.tap()
                XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 10))
                let onboarding = app.descendants(matching: .any)["settings.hub.about.onboarding"]
                XCTAssertTrue(onboarding.waitForExistence(timeout: 10))
                onboarding.tap()
                let skipPractice = app.buttons["onboarding.skipPractice"]
                XCTAssertTrue(skipPractice.waitForExistence(timeout: 10))
                skipPractice.tap()
                let skipTargets = app.buttons["onboarding.targets.skip"]
                XCTAssertTrue(skipTargets.waitForExistence(timeout: 10))
                skipTargets.tap()
                let assistantContinue = app.buttons["onboarding.assistant.continue"]
                XCTAssertTrue(assistantContinue.waitForExistence(timeout: 10))
                XCTAssertTrue(app.staticTexts["OpenAI"].exists || app.buttons["Provider"].value as? String == "OpenAI")
                assistantContinue.tap()
                XCTAssertTrue(app.navigationBars["Other Options"].waitForExistence(timeout: 10))
                let weightLoss = app.switches["onboarding.weight-loss"]
                let generateImages = app.switches["onboarding.generate-food-images"]
                func setNativeSwitch(_ element: XCUIElement, to value: String) {
                    XCTAssertTrue(element.waitForExistence(timeout: 10))
                    // A native Form switch may expose the full labeled row as its frame.
                    element.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                    let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
                    XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, "Switch \(element.identifier) should change to \(value)")
                }
                XCTAssertEqual(weightLoss.value as? String, "0")
                XCTAssertEqual(generateImages.value as? String, "1")
                let gradient = app.descendants(matching: .any)["onboarding.background-gradient"]
                for _ in 0..<5 where !(gradient.exists && gradient.isHittable) { app.swipeUp() }
                XCTAssertTrue(gradient.waitForExistence(timeout: 10))
                if screens.contains("settings-onboarding-gradient") { capture("settings-onboarding-gradient") }
                gradient.tap()
                XCTAssertTrue(app.navigationBars["Background gradient"].waitForExistence(timeout: 10))
                let original = app.buttons["settings.gradient.appDefault"]
                XCTAssertTrue(original.waitForExistence(timeout: 10))
                XCTAssertTrue(original.isSelected, "Skipping customization must leave the saved palette untouched")
                app.navigationBars["Background gradient"].buttons.element(boundBy: 0).tap()
                setNativeSwitch(weightLoss, to: "1")
                if screens.contains("settings-onboarding-weight-loss") { capture("settings-onboarding-weight-loss") }
                gradient.tap()
                let weightLossPreset = app.buttons["settings.gradient.weightLoss"]
                XCTAssertTrue(weightLossPreset.waitForExistence(timeout: 10))
                XCTAssertTrue(weightLossPreset.isSelected)
                app.navigationBars["Background gradient"].buttons.element(boundBy: 0).tap()
                setNativeSwitch(weightLoss, to: "0")
                setNativeSwitch(generateImages, to: "0")
                setNativeSwitch(generateImages, to: "1")
                let finish = app.buttons["onboarding.finish"]
                XCTAssertTrue(finish.waitForExistence(timeout: 10))
                finish.tap()
                XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 10))
                app.navigationBars["About"].buttons.element(boundBy: 0).tap()
                XCTAssertTrue(settingsVisible())
                for _ in 0..<6 { app.swipeDown() }
            }
            // About and What's New share the same native navigation.
            if screens.contains("settings-about") || !screens.isDisjoint(with: whatsNewScreens) {
                let about = app.descendants(matching: .any)["settings.hub.about"]
                for _ in 0..<6 where !(about.exists && about.isHittable) { app.swipeUp() }
                XCTAssertTrue(about.waitForExistence(timeout: 10), "Missing settings.hub.about")
                about.tap()
                XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 10))
                let onboarding = app.descendants(matching: .any)["settings.hub.about.onboarding"]
                XCTAssertTrue(onboarding.waitForExistence(timeout: 10))
                XCTAssertFalse(app.descendants(matching: .any)["settings.hub.about.widget-gallery"].exists)
                XCTAssertFalse(app.staticTexts["Widget Gallery"].exists)
                if screens.contains("settings-about") { capture("settings-about") }
                if !screens.isDisjoint(with: whatsNewScreens) {
                    let row = app.descendants(matching: .any)["settings.hub.about.whats-new"]
                    XCTAssertTrue(row.waitForExistence(timeout: 10), "Missing What's New row")
                    row.tap()
                    let lead = app.descendants(matching: .any)["whats-new.highlight.background-assistant"]
                    XCTAssertTrue(lead.waitForExistence(timeout: 10), "What's New did not open on 1.6")
                    if screens.contains("whats-new") { capture("whats-new") }
                    if screens.contains("whats-new-previous") {
                        let previous = app.buttons["1.5"]
                        XCTAssertTrue(previous.waitForExistence(timeout: 10), "Missing 1.5 tab")
                        previous.tap()
                        let recap = app.descendants(matching: .any)["whats-new.highlight.journal-history"]
                        XCTAssertTrue(recap.waitForExistence(timeout: 10), "1.5 recap did not appear")
                        capture("whats-new-previous")
                    }
                    app.buttons["Done"].firstMatch.tap()
                    XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 10))
                }
                app.navigationBars["About"].buttons.element(boundBy: 0).tap()
                XCTAssertTrue(settingsVisible(), "Settings did not return after What's New")
                for _ in 0..<6 { app.swipeDown() }
            }
            if screens.contains("settings-bottom") {
                for _ in 0..<3 { app.swipeUp() }
                capture("settings-bottom")
                for _ in 0..<3 { app.swipeDown() }
            }
            if screens.contains("settings-search") {
                let search = app.descendants(matching: .any)["settings.hub.search"]
                XCTAssertTrue(search.waitForExistence(timeout: 10))
                search.tap()
                search.typeText("food")
                capture("settings-search")
            }
        }
        // Interaction evidence is opt-in, separate from the established gallery.
        // Each route relaunches with an isolated fixture store and native motion.
        for screen in Self.journalInteractionScreens.sorted() where screens.contains(screen) {
            captureJournalInteraction(screen, in: app, capture: capture)
        }
        if screens.contains("log-food-expanded-editor") {
            captureExpandedEditor(in: app, capture: capture)
        }
        if !Self.logFoodArtworkScreens.isDisjoint(with: screens) {
            captureArtworkLayouts(screens, in: app, capture: capture)
        }
        let logFoodScreens = screens.intersection(Self.logFoodInteractionScreens)
        let automaticScreens = logFoodScreens.subtracting(Self.artworkTravelScreens)
        let travelScreens = logFoodScreens.intersection(Self.artworkTravelScreens)
        for group in [automaticScreens, travelScreens] where !group.isEmpty {
            captureLogFoodInteractions(group, in: app, capture: capture)
        }
        if !Self.editRowScreens.isDisjoint(with: screens) {
            captureEditRowDeletion(screens, in: app, capture: capture)
        }
        if screens.contains("scan-add-angle") {
            // Relaunch with the existing camera-free Lightbox demo. A separate
            // process keeps the usual white/inert `scan` gallery unchanged.
            app.terminate()
            app.launchEnvironment.removeValue(forKey: "OFJ_FIXTURE_ACCENT_THEME")
            app.launchEnvironment["OFJ_SCAN_REVIEW_DEMO"] = "interactive"
            app.launchEnvironment["OFJ_RECORD_MOTION"] = "1"
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))

            let shutter = app.buttons["Capture photo"]
            let addAngle = app.buttons["scan.review.add-angle"]
            let chip = app.descendants(matching: .any)["scan.camera.intent"]
            let hero = app.descendants(matching: .any)["scan.review.hero"]

            func waitForTap(_ element: XCUIElement) {
                let ready = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "exists == true AND hittable == true"),
                    object: element
                )
                XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed,
                               "Missing tappable Lightbox control: \(element.debugDescription)")
            }

            // The demo opens the actual Journal scan sheet with a generated
            // meal; no camera permission, Photos access, or provider calls.
            waitForTap(shutter)
            shutter.tap()
            waitForTap(addAngle)
            XCTAssertTrue(hero.waitForExistence(timeout: 5))
            XCTAssertEqual(hero.label, "Photo 1 of 1")
            addAngle.tap()
            XCTAssertTrue(chip.waitForExistence(timeout: 10))
            XCTAssertEqual(chip.label, "Angle 2 of 10")
            waitForTap(shutter)
            // Capture settled motion, not a valid intermediate mask frame.
            RunLoop.current.run(until: Date().addingTimeInterval(0.65))
            capture("scan-add-angle")

            // Cancel an additional angle; the first photo must survive.
            app.buttons["Exit camera"].tap()
            XCTAssertTrue(chip.waitForNonExistence(timeout: 5))
            waitForTap(addAngle)
            XCTAssertEqual(hero.label, "Photo 1 of 1")
            addAngle.tap()
            XCTAssertTrue(chip.waitForExistence(timeout: 5))
            XCTAssertEqual(chip.label, "Angle 2 of 10")
            waitForTap(shutter)
            shutter.tap()
            waitForTap(addAngle)
            XCTAssertEqual(hero.label, "Photo 2 of 2")
            addAngle.tap()
            XCTAssertTrue(chip.waitForExistence(timeout: 5))
            XCTAssertEqual(chip.label, "Angle 3 of 10")
            app.buttons["Exit camera"].tap()
            XCTAssertTrue(chip.waitForNonExistence(timeout: 5))

            // Grow the real review to ten using the Debug-only generated
            // Library action. The Add angle and Library tiles must remain
            // tappable while the thumbnail strip scrolls independently.
            let library = app.buttons["scan.review.library"]
            func waitForHero(_ expected: String) {
                XCTAssertTrue(hero.waitForExistence(timeout: 10))
                let label = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "label == %@", expected), object: hero
                )
                XCTAssertEqual(XCTWaiter.wait(for: [label], timeout: 15), .completed)
            }
            for count in 3...9 {
                waitForTap(library)
                library.tap()
                waitForHero("Photo \(count) of \(count)")
            }
            waitForTap(addAngle)
            addAngle.tap()
            XCTAssertTrue(chip.waitForExistence(timeout: 5))
            XCTAssertEqual(chip.label, "Angle 10 of 10")
            waitForTap(shutter)
            shutter.tap()
            waitForHero("Photo 10 of 10")
            XCTAssertTrue(addAngle.waitForNonExistence(timeout: 5))
            XCTAssertTrue(library.waitForNonExistence(timeout: 5))
            // The recording includes the ten-photo review, a freed slot,
            // and the complete handoff. The gallery still exports Angle 2.
            let remove = app.buttons["scan.review.remove"]
            waitForTap(remove)
            remove.tap()
            waitForHero("Photo 9 of 9")
            waitForTap(library)
            library.tap()
            waitForHero("Photo 10 of 10")
            let ask = app.buttons["scan.ask-assistant"]
            waitForTap(ask)
            // The native accessibility target must belong to the visible
            // capsule, not the aspect-filled backdrop. A previous screenshot
            // run tapped the upper-left corner of the review instead.
            let context = app.textFields["scan.review.context"]
            XCTAssertTrue(context.exists)
            XCTAssertTrue(app.frame.contains(ask.frame), "Ask Assistant accessibility frame exceeds the screen: \(ask.frame)")
            XCTAssertGreaterThanOrEqual(ask.frame.minY, context.frame.maxY - 1,
                                        "Ask Assistant accessibility frame overlaps the review")
            XCTAssertTrue(ask.isEnabled)
            ask.tap()
            XCTAssertTrue(ask.waitForNonExistence(timeout: 20), "Ask Assistant did not dismiss the scan review")
            let attachments = app.scrollViews["assistant.attachments"].firstMatch
            XCTAssertTrue(attachments.waitForExistence(timeout: 15), "The scan handoff did not reach the composer")
            let final = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", "Photo 10 of 10")).firstMatch
            // A 10-photo strip is wider than the composer; its final image
            // must be reachable rather than overflowing the composer.
            let removeTenth = app.buttons["Remove photo 10"].firstMatch
            for _ in 0..<6 where !(removeTenth.exists && removeTenth.isHittable) {
                attachments.swipeLeft()
            }
            XCTAssertTrue(final.exists, "Missing tenth staged scan photo")
            XCTAssertTrue(removeTenth.exists && removeTenth.isHittable, "Tenth photo is not reachable in the composer")
        }
        app.terminate()
    }
}

extension XCUIApplication {
    func tapGalleryTab(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let tabBarButton = tabBars.buttons[title].firstMatch
        if tabBarButton.waitForExistence(timeout: 2), tabBarButton.isHittable {
            tabBarButton.tap()
            return
        }
        let candidates = descendants(matching: .any).matching(NSPredicate(format: "label == %@", title))
        for index in 0..<min(candidates.count, 6) {
            let candidate = candidates.element(boundBy: index)
            if candidate.isHittable {
                candidate.tap()
                return
            }
        }
        XCTFail("Could not open the \(title) tab", file: file, line: line)
    }

    @MainActor
    func openGalleryLogFood(_ food: XCUIElement) {
        food.tap()
        let log = buttons["food-bank.preview.log"].firstMatch
        if log.exists && log.isHittable { log.tap() }
    }

    /// iPhone logging closes with the sheet grabber; iPad and editing keep an X.
    func closeLogFood() {
        let close = buttons["log-food.close"].firstMatch
        if close.exists { return close.tap() }
        let window = windows.firstMatch
        let grabber = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.085))
        grabber.press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)),
                      withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(buttons["log-food.submit"].firstMatch.waitForNonExistence(timeout: 8))
    }
}
