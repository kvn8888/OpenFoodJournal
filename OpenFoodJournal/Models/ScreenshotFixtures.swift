// Deterministic visual-test data. No fixture content is compiled into Release.
import Foundation

/// The visible calendar follows real time except in an explicitly opted-in
/// Debug screenshot run. Persistence and service clocks are not overridden.
enum AppPresentationDate {
    static var now: Date {
        #if DEBUG
        if ScreenshotConfiguration.isEnabled {
            return ScreenshotConfiguration.referenceDate
        }
        #endif
        return Date()
    }
}

#if DEBUG
import SwiftData
import UIKit

enum ScreenshotConfiguration {
    static let referenceDate = Date(timeIntervalSince1970: 1_786_536_000) // 2026-08-12 12:00 UTC

    static func isEnabled(in environment: [String: String]) -> Bool {
        environment["OFJ_UI_TEST_MODE"] == "1" && environment["OFJ_SCREENSHOT_MODE"] == "1"
    }

    // Launch flags cannot change during a capture. Cache this because calendars
    // ask for the presentation date once per visible day cell.
    static let isEnabled: Bool = isEnabled(in: ProcessInfo.processInfo.environment)

    /// Tab to open at launch for the experimental deep-link screenshot lane
    /// (`OFJ_SCREENSHOT_ROUTE=journal|foodBank|history|assistant`). Lets CI
    /// capture a tab root with `simctl io screenshot` instead of driving the
    /// app through XCUITest. Screenshot fixture launches only.
    static func launchTab(in environment: [String: String]) -> AppTab? {
        guard isEnabled(in: environment), let route = environment["OFJ_SCREENSHOT_ROUTE"] else { return nil }
        return AppTab(rawValue: route)
    }

    @MainActor
    static func prepare() {
        guard isEnabled else { return }
        NSTimeZone.default = TimeZone(secondsFromGMT: 0)!
        // A composer motion recording needs real animations; stills do not.
        // `OFJ_RECORD_MOTION=1` keeps them for the iPad design recordings.
        if !AssistantComposerDemo.isActive && ProcessInfo.processInfo.environment["OFJ_RECORD_MOTION"] != "1" {
            UIView.setAnimationsEnabled(false)
        }
        let defaults = UserDefaults.standard
        // Explicit values make fresh and repeated launches produce the same UI.
        defaults.set(false, forKey: "healthkit.enabled")
        let environment = ProcessInfo.processInfo.environment
        if environment["OFJ_FIXTURE_ONBOARDING_OPTIONS"] == "1" {
            defaults.removeObject(forKey: FoodBankEmojiSettings.autoGenerateKey)
            defaults.removeObject(forKey: AIProviderSettings.foodIconImageProviderKey)
        } else {
            defaults.set(false, forKey: FoodBankEmojiSettings.autoGenerateKey)
        }
        defaults.set(environment["OFJ_FIXTURE_ART_RESOLUTION"] != "emoji", forKey: FoodBankEmojiSettings.useGeneratedIconImagesKey)
        defaults.set(environment["OFJ_FIXTURE_ART_TAP"] == "1", forKey: LogFoodArtworkLayout.manualResizeKey)
        defaults.set(true, forKey: JournalAppearanceSettings.showFoodImagesKey)
        defaults.set(FoodCollectionName.defaultUsePantry, forKey: FoodCollectionName.usePantryKey)
        defaults.set(JournalPalette().encoded, forKey: JournalPalette.storageKey)
        // iPad Journal experiments: `OFJ_FIXTURE_JOURNAL_DESIGN=focus|table` and
        // `OFJ_FIXTURE_JOURNAL_TABLE=byMeal|bySize|sideCards`.
        defaults.set(JournalPadDesign.resolved(stored: environment["OFJ_FIXTURE_JOURNAL_DESIGN"]).rawValue,
                     forKey: JournalPadDesign.storageKey)
        defaults.set(JournalTableArrangement.resolved(stored: environment["OFJ_FIXTURE_JOURNAL_TABLE"]).rawValue,
                     forKey: JournalTableArrangement.storageKey)
        // Only explicitly selected native interaction captures use a non-default
        // accent. The normal screenshot gallery remains Blue.
        let requestedAccent = ProcessInfo.processInfo.environment["OFJ_FIXTURE_ACCENT_THEME"]
            ?? OFJAccentTheme.systemBlue.rawValue
        defaults.set(OFJAccentTheme.resolved(from: requestedAccent).rawValue, forKey: OFJAccentTheme.storageKey)
        // The fixture tracks fiber, sodium and potassium, so pinning one leaves
        // the other two in the full scroller and the History capture shows both
        // the Pinned row and the unpinned one.
        defaults.set(PinnedMicronutrientSettings.encode(["fiber"]),
                     forKey: PinnedMicronutrientSettings.idsKey)
        defaults.set(2_200.0, forKey: "goals.calories")
        defaults.set(150.0, forKey: "goals.protein")
        defaults.set(250.0, forKey: "goals.carbs")
        defaults.set(70.0, forKey: "goals.fat")
        // The edit hint is shown once per device; each opt-in visual fixture
        // should start with an unseen hint without changing normal launches.
        if ProcessInfo.processInfo.environment["OFJ_FIXTURE_LOG_FOOD_PASS2"] == "1" {
            defaults.removeObject(forKey: LogFoodSheet.assistantHintSeenKey)
        }
    }
}

@MainActor
enum ScreenshotFixtures {
    static let foodNames = ["Berry yogurt bowl", "Avocado toast", "Chicken rice bowl",
                            "Greek yogurt", "Salmon and greens", "Blueberries"]

    /// This must never be used against a user's on-disk database.
    static func seed(in context: ModelContext) throws {
        precondition(context.container.configurations.allSatisfy(\.isStoredInMemoryOnly))
        guard try context.fetchCount(FetchDescriptor<SavedFood>()) == 0,
              try context.fetchCount(FetchDescriptor<DailyLog>()) == 0 else {
            return
        }
        let date = ScreenshotConfiguration.referenceDate
        let preferences = Preferences.current(in: context)
        // Shelf stays off for the established gallery; the iPad design review
        // opts in so the Journal overview can show its Shelf fits.
        preferences.shelfRecommendationsEnabled = ProcessInfo.processInfo.environment["OFJ_FIXTURE_SHELF"] == "1"
        preferences.ringSlot4 = "fiber"
        preferences.ringSlot5 = "sodium"
        let emojis = ["🥣", "🥑", "🍲", "🥛", "🥗", "🫐"]
        let nutrition: [(Double, Double, Double, Double, Double)] = [
            (380, 27, 48, 10, 300), (320, 12, 34, 17, 160),
            (610, 44, 68, 18, 420), (160, 20, 12, 3, 170),
            (520, 42, 20, 30, 350), (84, 1, 21, 0.5, 148),
        ]
        let artwork = ProcessInfo.processInfo.environment["OFJ_FIXTURE_ART_RESOLUTION"]
        let photo = artwork.flatMap { kind in
            AssistantComposerDemo.sampleImage(index: 0).pngData().flatMap {
                AssistantPhotoCache.jpeg($0, pixels: kind == "legacy" ? 160 : 512, quality: 0.9)
            }
        }
        var foods: [SavedFood] = []
        for index in foodNames.indices {
            let values = nutrition[index]
            let fixturePhoto = index == 0 ? photo : nil
            let food = SavedFood(
                id: id(index + 1), name: foodNames[index], emoji: emojis[index],
                generatedIconImageData: fixturePhoto ?? icon(emojis[index]),
                generatedIconImageMimeType: fixturePhoto == nil ? "image/png" : "image/jpeg",
                generatedIconImageUpdatedAt: date, createdAt: date.addingTimeInterval(-Double(index) * 60),
                calories: values.0, protein: values.1, carbs: values.2, fat: values.3,
                micronutrients: ["fiber": .init(value: 5, unit: "g"),
                                "sodium": .init(value: 180, unit: "mg"),
                                "potassium": .init(value: 420, unit: "mg")],
                serving: .mass(grams: values.4), servingQuantity: 1, servingUnit: "serving",
                isOnShelf: true
            )
            // Real persistence clocks must stay independent of the fixed gallery date.
            food.shelfAddedAt = Date.now
            context.insert(food)
            foods.append(food)
        }

        // Explicit expiry evidence: one food's pin and last use are eight days
        // old (still active), another's are fifteen days old (cosmetic archive),
        // and recent pins remain alongside them.
        // Only this synthetic capture changes the normal fixture ordering.
        if ProcessInfo.processInfo.environment["OFJ_FIXTURE_SHELF_EXPIRY"] == "1" {
            let expired = Date.now.addingTimeInterval(-8 * 86_400)
            foods[0].shelfAddedAt = expired
            foods[0].lastUsedAt = expired
            let old = Date.now.addingTimeInterval(-15 * 86_400)
            foods[5].shelfAddedAt = old
            foods[5].lastUsedAt = old
        }

        // Opt-in pinned-header/editor routes need real title/subtitle content
        // and a few editable micronutrients. Keep the ordinary gallery fixture
        // unchanged.
        if ProcessInfo.processInfo.environment["OFJ_FIXTURE_LOG_FOOD_PASS2"] == "1" {
            let food = foods[0]
            food.brand = "Meadow Dairy"
            food.micronutrients.merge([
                "calcium": .init(value: 240, unit: "mg"),
                "iron": .init(value: 1.6, unit: "mg"),
                "vitamin_c": .init(value: 16, unit: "mg"),
            ]) { current, _ in current }
        }

        if ProcessInfo.processInfo.environment["OFJ_FIXTURE_EDIT_ROW_DELETION"] == "1" {
            foods[0].servingMappings = [
                ServingMapping(from: .init(value: 1, unit: "bowl"), to: .init(value: 300, unit: "g")),
                ServingMapping(from: .init(value: 1, unit: "scoop"), to: .init(value: 50, unit: "g"))
            ]
        }

        // Independent container recency, intentionally unlike global use.
        // Only the picker and container-list reviews opt into this history.
        if ProcessInfo.processInfo.environment["OFJ_FIXTURE_CONTAINER_PICKER"] == "1" {
            for (index, foodIndex) in [3, 5].enumerated() {
                let food = foods[foodIndex]
                if ProcessInfo.processInfo.environment["OFJ_FIXTURE_CONTAINER_LIST"] == "1" {
                    food.brand = index == 0 ? "Meadow Dairy" : "Orchard"
                }
                let container = TrackedContainer.from(food, startWeight: 500, gramsPerServing: nutrition[foodIndex].4)
                container.id = id(3_000 + index)
                container.startDate = date.addingTimeInterval(-3_600 * Double(index + 1))
                if index == 1 {
                    container.finalWeight = 350
                    container.completedDate = date
                }
                context.insert(container)
            }
        }

        // Fixed meals over four weeks populate both calendar and trend views.
        let meals: [MealType] = [.breakfast, .breakfast, .lunch, .snack]
        for offset in -27...0 {
            let day = Calendar.current.date(byAdding: .day, value: offset, to: date)!
            let log = DailyLog(date: day, id: id(100 + offset + 27))
            context.insert(log)
            var entries: [NutritionEntry] = []
            for index in 0..<4 {
                let food = foods[index]
                let factor = offset == 0 ? 1.0 : 0.8 + Double((-offset) % 6) * 0.17
                let timestamp = Calendar.current.date(bySettingHour: [8, 8, 12, 15][index],
                                                     minute: index == 1 ? 15 : 0, second: 0, of: day)!
                let entry = NutritionEntry(
                    id: id(1_000 + (offset + 27) * 4 + index), timestamp: timestamp,
                    name: food.name, mealType: meals[index],
                    calories: food.calories * factor, protein: food.protein * factor,
                    carbs: food.carbs * factor, fat: food.fat * factor,
                    micronutrients: food.micronutrients.mapValues {
                        MicronutrientValue(value: $0.value * factor, unit: $0.unit)
                    },
                    serving: food.serving, servingCount: factor,
                    servingQuantity: factor, servingUnit: "serving", savedFoodID: food.id
                )
                context.insert(entry)
                entry.dailyLog = log
                entries.append(entry)
            }
            // `OFJ_FIXTURE_BUSY_DAY=1`: nine foods today, over several goals, with
            // one linked to no saved food so the fallback symbol is visible.
            if offset == 0, ProcessInfo.processInfo.environment["OFJ_FIXTURE_BUSY_DAY"] == "1" {
                let extras: [(String, String?, MealType, Int, Int, Double, Double, Double, Double, Double, Double)] = [
                    ("Coffee with milk", "☕️", .breakfast, 8, 20, 60, 3, 6, 3, 0, 45),
                    ("Banana", "🍌", .snack, 10, 15, 105, 1, 27, 0, 3, 1),
                    ("Side salad", nil, .lunch, 12, 10, 140, 4, 12, 9, 4, 210),
                    ("Salmon roll", "🍣", .dinner, 18, 45, 420, 26, 58, 8, 3, 760),
                    ("Oat cookie", "🍪", .snack, 20, 30, 150, 2, 20, 7, 1, 95),
                ]
                for (index, extra) in extras.enumerated() {
                    let nutrients = ["fiber": MicronutrientValue(value: extra.9, unit: "g"),
                                     "sodium": MicronutrientValue(value: extra.10, unit: "mg")]
                    let entry = NutritionEntry(
                        id: id(4_000 + index),
                        timestamp: Calendar.current.date(bySettingHour: extra.3, minute: extra.4, second: 0, of: day)!,
                        name: extra.0, mealType: extra.2,
                        calories: extra.5, protein: extra.6, carbs: extra.7, fat: extra.8, micronutrients: nutrients
                    )
                    if let emoji = extra.1 {
                        let food = SavedFood(
                            id: id(50 + index), name: extra.0, emoji: emoji, generatedIconImageData: icon(emoji),
                            generatedIconImageMimeType: "image/png", generatedIconImageUpdatedAt: date, createdAt: date,
                            calories: extra.5, protein: extra.6, carbs: extra.7, fat: extra.8, micronutrients: nutrients
                        )
                        context.insert(food)
                        entry.savedFoodID = food.id
                    }
                    context.insert(entry)
                    entry.dailyLog = log
                    entries.append(entry)
                }
            }
            log.entries = entries
        }

        let thread = ChatThread(title: "Today's nutrition")
        thread.id = id(2_000)
        thread.createdAt = date
        thread.updatedAt = date
        context.insert(thread)
        let question = ChatMessage(role: .user, text: "How am I doing today?", timestamp: date)
        let answer = ChatMessage(
            role: .model,
            text: "You've logged **1,470 calories** and **103 g of protein** so far.\n\n"
                + "A dinner with vegetables and a protein source would fit the rest of your day. "
                + "You have **730 calories remaining** toward your 2,200-calorie goal.",
            timestamp: date.addingTimeInterval(1)
        )
        for (index, message) in [question, answer].enumerated() {
            message.id = id(2_001 + index)
            message.transcriptOrdinal = Int64(index + 1)
            context.insert(message)
            message.thread = thread
        }
        thread.messages = [question, answer]
        try context.save()
    }

    private static func id(_ number: Int) -> UUID {
        // The fixed decimal suffix is always a valid 12-character UUID segment.
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number))!
    }

    private static func icon(_ emoji: String) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        // The experimental iPad designs show pictures large; real ones are, too.
        if ProcessInfo.processInfo.environment["OFJ_FIXTURE_JOURNAL_DESIGN"] != nil {
            return UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).pngData { _ in
                (emoji as NSString).draw(at: CGPoint(x: 8, y: 0), withAttributes: [.font: UIFont.systemFont(ofSize: 200)])
            }
        }
        return UIGraphicsImageRenderer(size: CGSize(width: 80, height: 80), format: format)
            .pngData { _ in
                (emoji as NSString).draw(in: CGRect(x: 8, y: 4, width: 64, height: 72),
                                        withAttributes: [.font: UIFont.systemFont(ofSize: 58)])
            }
    }
}
#endif
